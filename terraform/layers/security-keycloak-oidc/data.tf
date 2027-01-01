
data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "security_vault_downstream_pki" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-pki" }
}

data "terraform_remote_state" "security_vault_downstream_credentials" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-credentials" }
}

# keycloak/keycloak 5.7.0 lacks write-only initial_password.value_wo, preventing ephemeral vault_kv_secret_v2 use here.
data "vault_kv_secret_v2" "oidc_user_initial_passwords" {
  count    = length(var.oidc_users) > 0 ? 1 : 0
  provider = vault.downstream
  mount    = local.state.security_vault_downstream_credentials.credential_paths.keycloak_oidc_users.mount
  name     = local.state.security_vault_downstream_credentials.credential_paths.keycloak_oidc_users.path
}

data "terraform_remote_state" "platform_keycloak_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-keycloak-frontend" }
}

data "terraform_remote_state" "platform_keycloak_frontend_operators" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-keycloak-frontend-operators" }
}

ephemeral "vault_kv_secret_v2" "keycloak_admin" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["keycloak"]["frontend"].app
}

data "terraform_remote_state" "foundation_libvirt_resources" {
  backend = "http"
  config  = { address = "${local._state_base}/foundation-libvirt-resources" }
}

ephemeral "vault_kv_secret_v2" "keycloak_cluster" {
  count    = local.is_runtime_talos ? 1 : 0
  provider = vault.downstream
  mount    = "secret"
  name     = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["keycloak"]["frontend"].cluster_config
}

ephemeral "vault_kv_secret_v2" "harbor_upstream_robot" {
  count    = local.flux_auth_enabled ? 1 : 0
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["harbor-upstream"]["frontend"].robot
}

# This health check re-validates etcd quorum convergence during apply operations.
ephemeral "talos_cluster_health" "this" {
  count = local.is_runtime_talos ? 1 : 0

  client_configuration = {
    ca_certificate     = ephemeral.vault_kv_secret_v2.keycloak_cluster[0].data["talos_ca_certificate_b64"]
    client_certificate = ephemeral.vault_kv_secret_v2.keycloak_cluster[0].data["talos_client_certificate_b64"]
    client_key         = ephemeral.vault_kv_secret_v2.keycloak_cluster[0].data["talos_client_key_b64"]
  }
  control_plane_nodes = values(local.state.platform_keycloak_frontend.talos_cluster.hostonly_addresses)
  endpoints           = values(local.state.platform_keycloak_frontend.talos_cluster.hostonly_addresses)

  timeout = "10m"
}
