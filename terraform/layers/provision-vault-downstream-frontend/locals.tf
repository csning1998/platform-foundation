
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    platform_vault_downstream_frontend  = data.terraform_remote_state.platform_vault_downstream_frontend.outputs
    platform_vault_downstream_operators = data.terraform_remote_state.platform_vault_downstream_operators.outputs
    foundation_libvirt_resources        = data.terraform_remote_state.foundation_libvirt_resources.outputs
  }
}

# The platform layer publishes the runtime, and a runtime object remains null on the other runtime.
locals {
  foundation_owner_code     = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
  vault_downstream_runtime  = local.state.platform_vault_downstream_frontend.runtime
  is_runtime_talos          = local.vault_downstream_runtime.kubernetes_native
  vault_downstream_endpoint = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint
  foundation_kv_paths       = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["vault-downstream"]["frontend"]
}
