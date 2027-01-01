locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
    platform_vault_downstream_frontend = data.terraform_remote_state.platform_vault_downstream_frontend.outputs
  }

  vault_downstream_runtime       = local.state.platform_vault_downstream_frontend.runtime
  is_runtime_talos               = local.vault_downstream_runtime.kubernetes_native
  vault_downstream_talos_cluster = local.state.platform_vault_downstream_frontend.talos_cluster
  foundation_kv_paths            = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["vault-downstream"]["frontend"]

  vault_downstream_kubeconfig = local.is_runtime_talos ? yamldecode(base64decode(ephemeral.vault_kv_secret_v2.vault_cluster[0].data["content_b64"])) : null

  vault_downstream_api_server_connection = local.is_runtime_talos ? {
    host               = local.vault_downstream_kubeconfig.clusters[0].cluster.server
    ca_cert            = base64decode(local.vault_downstream_kubeconfig.clusters[0].cluster["certificate-authority-data"])
    client_certificate = base64decode(local.vault_downstream_kubeconfig.users[0].user["client-certificate-data"])
    client_key         = base64decode(local.vault_downstream_kubeconfig.users[0].user["client-key-data"])
    } : {
    host               = null
    ca_cert            = null
    client_certificate = null
    client_key         = null
  }

  # Upstream OCI registry avoids circular dependencies because Downstream Vault precedes Harbor Upstream.
  vault_downstream_operator_chart_repository = {
    cert_manager = "oci://quay.io/jetstack/charts"
  }

  required_operator_crds = toset([
    "certificates.cert-manager.io",
    "clusterissuers.cert-manager.io",
  ])
}
