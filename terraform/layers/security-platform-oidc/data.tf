
data "terraform_remote_state" "platform_vault_downstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-vault-downstream-frontend" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "security_vault_downstream_pki" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-pki" }
}

data "terraform_remote_state" "platform_harbor_upstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-frontend" }
}

data "terraform_remote_state" "platform_cilium_hubble" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-cilium-hubble" }
}

data "terraform_remote_state" "provision_cilium_hubble" {
  backend = "http"
  config  = { address = "${local._state_base}/provision-cilium-hubble" }
}

data "terraform_remote_state" "security_keycloak_oidc" {
  backend = "http"
  config  = { address = "${local._state_base}/security-keycloak-oidc" }
}

ephemeral "vault_kv_secret_v2" "harbor_upstream" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["harbor-upstream"]["frontend"].app
}

ephemeral "vault_kv_secret_v2" "harbor_oidc_client" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.oidc_client_paths.harbor_upstream_frontend
}

ephemeral "vault_kv_secret_v2" "vault_oidc_client" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.oidc_client_paths.vault_frontend
}

ephemeral "vault_kv_secret_v2" "cilium_hubble" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["cilium"]["hubble"].cluster_config
}

ephemeral "talos_cluster_health" "this" {
  client_configuration = {
    ca_certificate     = ephemeral.vault_kv_secret_v2.cilium_hubble.data["talos_ca_certificate_b64"]
    client_certificate = ephemeral.vault_kv_secret_v2.cilium_hubble.data["talos_client_certificate_b64"]
    client_key         = ephemeral.vault_kv_secret_v2.cilium_hubble.data["talos_client_key_b64"]
  }
  control_plane_nodes = values(local.state.platform_cilium_hubble.talos_cluster.hostonly_addresses)
  endpoints           = values(local.state.platform_cilium_hubble.talos_cluster.hostonly_addresses)

  timeout = "10m"
}
