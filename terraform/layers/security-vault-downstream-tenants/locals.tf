
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
    platform_vault_downstream_frontend = data.terraform_remote_state.platform_vault_downstream_frontend.outputs
    platform_spire_parent              = data.terraform_remote_state.platform_spire_parent.outputs
    provision_spire_parent             = data.terraform_remote_state.provision_spire_parent.outputs
    platform_haproxy_frontend          = data.terraform_remote_state.platform_haproxy_frontend.outputs
  }
}

locals {
  foundation_owner_code = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
  foundation_kv_paths   = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths
  spiffe_trust_domain   = local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain

  downstream_vault_config = {
    # Points to the Bastion Vault KV path written by provision-vault-downstream-frontend during init.
    init_kv_path   = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["vault-downstream"]["frontend"].init
    endpoint       = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.address
    ca_cert_path   = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.ca_cert_path
    pki_mount_path = local.state.platform_vault_downstream_frontend.pki_identity.intermediate_mount_path
  }

  # jwt_auth keeps the vault audience expected by workstation JWT-SVID wrappers.
  jwt_auth = {
    parent = {
      mount_path = vault_jwt_auth_backend.spire_parent.path
      audience   = "vault"
    }
  }

  # _spire_child_operator_targets lists post-Child component operators registered by provision-spire-child on the Child mount.
  _spire_child_operator_targets = {
    "cilium"          = { owner = local.foundation_owner_code, service = "cilium", component = "hubble" }
    "harbor-upstream" = { owner = local.foundation_owner_code, service = "harbor-upstream", component = "frontend" }
    "keycloak"        = { owner = local.foundation_owner_code, service = "keycloak", component = "frontend" }
  }

  # terraform_operators combines pre- and post-Child operators to bind exact SPIFFE IDs rather than a wildcard.
  terraform_operators = merge(
    local.state.provision_spire_parent.terraform_operator,
    module.spire_child_operator_identity.operator_identity.operators,
  )

  # workstation_cluster_name matches the workstation agent cluster name declared in provision-spire-parent on both SPIRE servers.
  workstation_cluster_name = "host-terraform-operator"
  tenant_operator          = local.terraform_operators["vault-downstream"]
  component_operators      = { for key, operator in local.terraform_operators : key => operator if key != "vault-downstream" }
}

# This block derives tenant identifiers from owner_code to avoid repeating it in inputs.
locals {
  tenants = {
    for key, t in var.tenants : "${local.foundation_owner_code}-${key}" => {
      issuer = t.issuer
      spiffe_id = (t.workload != null
        ? "spiffe://${local.spiffe_trust_domain}/${local.foundation_owner_code}/${t.workload.service}/${t.workload.component}"
        : "spiffe://${local.spiffe_trust_domain}/ns/${t.kubernetes.namespace}/sa/${t.kubernetes.service_account}"
      )
      kv_paths      = [for p in t.kv_paths : "${local.foundation_owner_code}/${p}"]
      kv_read_paths = [for p in t.kv_read_paths : "${local.foundation_owner_code}/${p}"]
      pki_roles     = [for r in t.pki_roles : "${local.foundation_owner_code}-${r}"]
    }
  }
}
