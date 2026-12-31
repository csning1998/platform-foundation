
data "terraform_remote_state" "platform_spire_child" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-spire-child" }
}

data "terraform_remote_state" "platform_spire_child_addons" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-spire-child-addons" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "platform_spire_parent" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-spire-parent" }
}

data "terraform_remote_state" "provision_spire_parent" {
  backend = "http"
  config  = { address = "${local._state_base}/provision-spire-parent" }
}

data "terraform_remote_state" "security_vault_downstream_pki" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-pki" }
}

ephemeral "vault_kv_secret_v2" "spire_child" {
  provider = vault.downstream

  mount = "secret"
  name  = local.spire_child_kv_paths.cluster
}

# Re-checks cluster health after platform-spire-child-addons completes Cilium and cert-manager installation.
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

# Reads the public cluster CA here to exclude ephemeral admin credentials from the Parent kubeconfig.
data "kubernetes_config_map_v1" "root_ca" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = "kube-root-ca.crt"
    namespace = "kube-system"
  }
}
