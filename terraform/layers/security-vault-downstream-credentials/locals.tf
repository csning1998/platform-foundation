
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
  }
}

# Defines provider inputs as root locals because provider blocks cannot reference module outputs.
locals {
  foundation_owner_code = local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code
  downstream_kv_paths   = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths

  # This path reads the normalized addon leaf emitted by foundation-libvirt-resources.
  kv_path_cilium_hubble_ui = local.state.security_vault_downstream_tenants.foundation_vault_path.addon_paths.hubble_ui

  downstream_vault = {
    endpoint     = local.state.security_vault_downstream_tenants.vault_downstream_url
    ca_cert_path = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
  }
}

# Authenticates the Downstream Vault operator via a SPIRE Parent JWT-SVID.
locals {
  terraform_operator_subject = { service = "vault-downstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
}
