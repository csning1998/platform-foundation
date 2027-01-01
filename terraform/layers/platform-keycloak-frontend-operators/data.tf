data "terraform_remote_state" "foundation_libvirt_resources" {
  backend = "http"
  config  = { address = "${local._state_base}/foundation-libvirt-resources" }
}

data "terraform_remote_state" "platform_keycloak_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-keycloak-frontend" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "security_vault_downstream_pki" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-pki" }
}

data "terraform_remote_state" "provision_harbor_upstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/provision-harbor-upstream-frontend" }
}

ephemeral "vault_kv_secret_v2" "keycloak_cluster" {
  count = local.is_runtime_talos ? 1 : 0
  mount = "secret"
  name  = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["keycloak"]["frontend"].cluster_config
}

# Reads the Harbor puller robot from downstream Vault so Helm OCI credentials stay out of state.
ephemeral "vault_kv_secret_v2" "harbor_upstream_robot" {
  count = local.is_runtime_talos ? 1 : 0
  mount = "secret"
  name  = local.harbor_robot_kv_path
}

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
