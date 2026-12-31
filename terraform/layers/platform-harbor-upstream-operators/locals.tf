locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    platform_harbor_upstream_frontend = data.terraform_remote_state.platform_harbor_upstream_frontend.outputs
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
  }

  terraform_operator_subject = { service = "harbor-upstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]

  harbor_runtime       = local.state.platform_harbor_upstream_frontend.runtime
  harbor_kubeconfig_kv = local.harbor_runtime.name == "rke2" ? local.state.platform_harbor_upstream_frontend.rke2_cluster.kubeconfig_kv : local.state.platform_harbor_upstream_frontend.talos_cluster.kubeconfig_kv
  harbor_kubeconfig    = yamldecode(base64decode(ephemeral.vault_kv_secret_v2.harbor_cluster.data["content_b64"]))
  harbor_cluster_info  = local.harbor_kubeconfig.clusters[0].cluster
  harbor_user_info     = local.harbor_kubeconfig.users[0].user

  harbor_api_server_connection = {
    host               = local.harbor_cluster_info.server
    ca_cert            = base64decode(local.harbor_cluster_info["certificate-authority-data"])
    client_certificate = base64decode(local.harbor_user_info["client-certificate-data"])
    client_key         = base64decode(local.harbor_user_info["client-key-data"])
  }

  # Upstream OCI registries avoid circular dependencies before Harbor Upstream serves as a mirror.
  harbor_operator_chart_repository = {
    cert_manager     = "oci://quay.io/jetstack/charts"
    external_secrets = "oci://ghcr.io/external-secrets/charts"
  }

  required_operator_crds = toset([
    "certificates.cert-manager.io",
    "clusterissuers.cert-manager.io",
    "clustersecretstores.external-secrets.io",
    "externalsecrets.external-secrets.io",
  ])

  required_external_secrets_webhooks = toset([
    "externalsecret-validate",
    "secretstore-validate",
  ])
}
