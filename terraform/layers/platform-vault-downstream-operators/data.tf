data "terraform_remote_state" "foundation_libvirt_resources" {
  backend = "http"
  config  = { address = "${local._state_base}/foundation-libvirt-resources" }
}

data "terraform_remote_state" "platform_vault_downstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-vault-downstream-frontend" }
}

ephemeral "vault_kv_secret_v2" "vault_cluster" {
  count    = local.is_runtime_talos ? 1 : 0
  provider = vault.bastion
  mount    = "secret"
  name     = local.foundation_kv_paths.cluster_config
}

# Re-checks full cluster health including kube-apiserver and node Ready (Cilium is embedded by Layer 1).
ephemeral "talos_cluster_health" "this" {
  count = local.is_runtime_talos ? 1 : 0

  client_configuration = {
    ca_certificate     = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_ca_certificate_b64"]
    client_certificate = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_client_certificate_b64"]
    client_key         = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_client_key_b64"]
  }
  control_plane_nodes = values(local.vault_downstream_talos_cluster.hostonly_addresses)
  endpoints           = values(local.vault_downstream_talos_cluster.hostonly_addresses)

  timeout = "10m"
}
