
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources = data.terraform_remote_state.foundation_libvirt_resources.outputs
  }
}

# Each registry field stores one category in JSON. The facts are not secret, while the provider marks every KV value as sensitive.
locals {
  registry_bastion = {
    for field, value in nonsensitive(data.vault_generic_secret.registry_bastion.data) : field => jsondecode(value)
  }
  stage_domains = jsondecode(nonsensitive(data.vault_generic_secret.registry_platform_network_allocation.data["stage_domains"]))

  bastion_pki_spire    = local.registry_bastion.pki.constrained_intermediates["pki-intermediate-spire"]
  bastion_pki_platform = local.registry_bastion.pki.constrained_intermediates["pki-leaf-platform"]

  bastion_pki_spire_cert_pem    = local.bastion_pki_spire.issuer_certs[local.bastion_pki_spire.root_ca_id]
  bastion_pki_platform_cert_pem = local.bastion_pki_platform.issuer_certs[local.bastion_pki_platform.root_ca_id]
}

locals {
  foundation_owner_code = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code

  # Extracts the SPIRE trust domain ("<stage>.<domain_suffix>") from module.terraform_layer_context.cluster_fqdn.
  # Asserts structural alignment with "<service_name>.<stage>.<domain_suffix>".
  # Pattern mismatches MUST trigger plan-time evaluation failure to prevent invalid trust domain propagation.
  spiffe_trust_domain      = regex("^[^.]+\\.(${module.terraform_layer_context.cluster_identity.stage}\\..+)$", module.terraform_layer_context.cluster_fqdn)[0]
  spire_parent_server_port = module.terraform_layer_context.primary_network_config.lb_config.ports.api.frontend_port
  spire_oidc_port          = module.terraform_layer_context.primary_network_config.lb_config.ports.oidc.frontend_port
  spire_parent_ip          = one(module.terraform_layer_context.cluster_network.node_ips)

  # Documentation: documentation/architecture/platform-spire-parent-frontend.md Section 1 Item C.
  oidc_issuer_chain_pem = "${trimspace(local.registry_bastion.pki.trust_anchors[local.bastion_pki_platform.root_ca_id])}\n${trimspace(local.bastion_pki_platform_cert_pem)}\n"

  # k8s:psat node attestation configures trusted ServiceAccount allowlists for downstream SPIRE child clusters.
  spire_child_k8s_psat_clusters = [
    for c_name, identity in local.state.foundation_libvirt_resources.foundation_topology.identity["spire"] : {
      name                       = identity.cluster_name
      service_account_allow_list = ["spire-system:spire-agent-upstream"]
    }
    if contains(local.state.foundation_libvirt_resources.foundation_topology.kubernetes_native_runtimes, local.state.foundation_libvirt_resources.foundation_topology.infrastructure[identity.cluster_name].runtime)
  ]

  ansible_template_config = {
    utils_asymmetric_routing_mss                   = module.terraform_layer_context.global_mss
    spire_parent_vip                               = module.terraform_layer_context.primary_network_config.lb_config.vip
    spire_parent_cluster_name                      = module.terraform_layer_context.cluster_identity.cluster_name
    platform_spire_parent_spire_parent_ip          = local.spire_parent_ip
    platform_spire_parent_spire_trust_domain       = local.spiffe_trust_domain
    platform_spire_parent_spire_parent_server_port = local.spire_parent_server_port
    platform_spire_parent_oidc_discovery_port      = local.spire_oidc_port
    platform_spire_parent_k8s_psat_clusters        = jsonencode(local.spire_child_k8s_psat_clusters)
    platform_spire_parent_owner_code               = local.foundation_owner_code

    # Documentation: documentation/architecture/platform-spire-parent-frontend.md Section 4 Item B.
    platform_spire_parent_oidc_fqdn = local.spire_parent_ip
  }

  # Every value is public. Ansible issues the secret ID and the listener key through the Vault Proxy, outside the state.
  ansible_extra_config = {
    ansible_user = module.terraform_layer_context.guest_vm_credentials.username

    platform_spire_parent_upstream_authority_url         = local.registry_bastion.vault.endpoint
    platform_spire_parent_upstream_authority_pki_mount   = local.bastion_pki_spire.mount_path
    platform_spire_parent_upstream_authority_auth_mount  = local.registry_bastion.vault.approle_auth_mount
    platform_spire_parent_upstream_authority_role_name   = vault_approle_auth_backend_role.spire_parent_upstream_authority.role_name
    platform_spire_parent_upstream_authority_role_id     = vault_approle_auth_backend_role.spire_parent_upstream_authority.role_id
    platform_spire_parent_upstream_authority_ca_cert_b64 = base64encode(local.registry_bastion.vault.listener_ca_cert_pem)
    platform_spire_parent_oidc_pki_mount                 = vault_pki_secret_backend_role.oidc_discovery.backend
    platform_spire_parent_oidc_pki_role_name             = vault_pki_secret_backend_role.oidc_discovery.name
    platform_spire_parent_oidc_common_name               = module.terraform_layer_context.cluster_fqdn
    platform_spire_parent_oidc_ip_sans                   = join(",", module.terraform_layer_context.cluster_network.node_ips)
    platform_spire_parent_oidc_issuer_chain_b64          = base64encode(local.oidc_issuer_chain_pem)
    platform_spire_parent_trust_domain_reinitialization  = var.spire_trust_domain_reinitialization
    platform_spire_parent_telemetry_source_cidrs         = jsonencode(var.observability_config.scraper_cidrs)
  }
}

# The inputs omit the project code, because cluster names derive from the foundation topology.
locals {
  primary_role_candidates = [for role, cfg in var.service_config : role if cfg.primary]
  primary_role            = length(local.primary_role_candidates) > 0 ? local.primary_role_candidates[0] : one(keys(var.service_config))

  target_clusters = {
    for role, cfg in var.service_config :
    role => local.state.foundation_libvirt_resources.foundation_topology.identity[cfg.catalog.service][cfg.catalog.component].cluster_name
  }
}
