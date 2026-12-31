data "terraform_remote_state" "platform_spire_child" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-spire-child" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

ephemeral "vault_kv_secret_v2" "spire_child" {
  mount = "secret"
  name  = local.spire_child_cluster_config_kv
}

# Re-checks full cluster health including kube-apiserver and node Ready (Cilium is embedded by Layer 1).
ephemeral "talos_cluster_health" "this" {
  client_configuration = {
    ca_certificate     = ephemeral.vault_kv_secret_v2.spire_child.data["talos_ca_certificate_b64"]
    client_certificate = ephemeral.vault_kv_secret_v2.spire_child.data["talos_client_certificate_b64"]
    client_key         = ephemeral.vault_kv_secret_v2.spire_child.data["talos_client_key_b64"]
  }
  control_plane_nodes = values(local.state.platform_spire_child.talos_cluster.hostonly_addresses)
  endpoints           = values(local.state.platform_spire_child.talos_cluster.hostonly_addresses)

  timeout = "10m"
}
