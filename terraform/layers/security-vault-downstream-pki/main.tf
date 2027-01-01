
# This module keeps the intermediate private key in Downstream Vault and sends only the CSR to Bastion Vault.
module "vault_pki_setup" {
  source = "../../modules/vault-provisioning/vault-pki-setup"
  providers = {
    vault.issuing = vault.downstream
    vault.signing = vault.bastion
  }

  vault_config = {
    endpoint                     = local.downstream_vault.endpoint
    bastion_pki_inter_mount_path = local.bastion_pki_downstream.mount_path
  }
  pki_settings = {
    intermediate_ca_common_name = local.state.platform_vault_downstream_frontend.pki_identity.intermediate_ca_common_name
    intermediate_dns_names      = [local.state.platform_vault_downstream_frontend.listener_identity.common_name]
  }
  pki_roles = local.pki_roles
  pki_engine_config = {
    path                      = local.downstream_vault.pki_mount_path
    default_lease_ttl_seconds = local.pki_lease_ttl_seconds
    max_lease_ttl_seconds     = local.pki_lease_ttl_seconds
  }
}

resource "terraform_data" "downstream_ec_issuer_trigger" {
  input = module.vault_pki_setup.pki_issuer.cert_b64
}

# These resources create management ACL policies bound to OIDC groups by security-platform-oidc.
resource "vault_policy" "management" {
  provider = vault.downstream
  for_each = local.management_identities

  name = each.key
  policy = jsonencode({
    path = merge(
      {
        "${module.vault_pki_setup.pki_issuer.mount_path}/issue/${local.pki_roles[each.key].name}" = {
          capabilities = ["create", "update"]
        }
      },
      local.workload_identity_extra_rules[each.key]
    )
  })
}

# trust_bundle_pem includes the separate Bastion listener CA alongside the PKI roots and issuing intermediates.
locals {
  trust_bundle_roots_pem = [
    for root_id in sort(keys(local.registry_bastion.pki.trust_anchors)) :
    trimspace(local.registry_bastion.pki.trust_anchors[root_id])
  ]

  trust_bundle_pem = join("\n", concat(
    [chomp(local.registry_bastion.vault.listener_ca_cert_pem)],
    local.trust_bundle_roots_pem,
    [
      trimspace(local.bastion_pki_downstream_cert_pem),
      trimspace(local.registry_bastion.pki.constrained_intermediates["pki-intermediate-vault-downstream"].issuer_certs["ml-dsa-87"]),
      chomp(local.bastion_pki_platform_cert_pem),
      chomp(base64decode(module.vault_pki_setup.pki_issuer.cert_b64)),
      chomp(vault_pki_secret_backend_root_sign_intermediate.downstream_ml_dsa.certificate),
    ]
  ))
}

resource "local_file" "trust_bundle" {
  content              = local.trust_bundle_pem
  filename             = "${path.module}/tls/trust-bundle.crt"
  file_permission      = "0644"
  directory_permission = "0755"
}

# Exports name-constrained intermediates to bound workstation GUI trust without unconstrained roots.
resource "local_file" "frontend_trust_anchors" {
  content = join("\n", [
    trimspace(local.bastion_pki_downstream_cert_pem),
    chomp(local.bastion_pki_platform_cert_pem),
  ])
  filename             = "${path.module}/tls/anchors/frontend-trust-anchors.crt"
  file_permission      = "0644"
  directory_permission = "0755"
}

resource "vault_kv_secret_v2" "registry_pki_ca_chain" {
  provider = vault.downstream

  mount = local.state.security_vault_downstream_tenants.vault_downstream_tenants.registry_mount
  name  = "platform/pki/ca-chain"
  data_json = jsonencode({
    trust_bundle_pem            = local.trust_bundle_pem
    downstream_issuer_chain_pem = "${trimspace(base64decode(module.vault_pki_setup.pki_issuer.cert_b64))}\n${trimspace(local.bastion_pki_downstream_cert_pem)}\n${trimspace(local.registry_bastion.pki.trust_anchors[local.bastion_pki_downstream.root_ca_id])}\n"
    spire_node_ca_cert_pem      = vault_pki_secret_backend_root_sign_intermediate.intermediate[local.node_pki_mount].certificate
    owner_issuer_chains = {
      for owner, o in local.owners : owner => join("\n", [
        trimspace(vault_pki_secret_backend_root_sign_intermediate.intermediate[o.pki.mount_path].certificate),
        trimspace(base64decode(module.vault_pki_setup.pki_issuer.cert_b64)),
        trimspace(local.bastion_pki_downstream_cert_pem),
        trimspace(local.registry_bastion.pki.trust_anchors[local.bastion_pki_downstream.root_ca_id]),
      ])
    }
  })
}
