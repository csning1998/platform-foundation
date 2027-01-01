locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    platform_spire_child              = data.terraform_remote_state.platform_spire_child.outputs
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
  }

  terraform_operator_subject = { service = "spire", component = "child" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]

  spire_child_cluster_config_kv = local.state.platform_spire_child.foundation_vault_path.kv_paths["spire"]["child"].cluster_config
  spire_child_kubeconfig        = yamldecode(base64decode(ephemeral.vault_kv_secret_v2.spire_child.data["content_b64"]))
  spire_child_cluster_info      = local.spire_child_kubeconfig.clusters[0].cluster
  spire_child_user_info         = local.spire_child_kubeconfig.users[0].user

  spire_child_api_server_connection = {
    host               = local.spire_child_cluster_info.server
    ca_cert            = base64decode(local.spire_child_cluster_info["certificate-authority-data"])
    client_certificate = base64decode(local.spire_child_user_info["client-certificate-data"])
    client_key         = base64decode(local.spire_child_user_info["client-key-data"])
  }

  spire_child_chart_repository = {
    cert_manager = "oci://quay.io/jetstack/charts"
    spire_crds   = "https://spiffe.github.io/helm-charts-hardened/"
  }
  spire_child_cert_manager_namespace = "cert-manager"
  spire_child_crds_namespace         = "kube-system"
  required_crds = toset([
    "ciliumloadbalancerippools.cilium.io",
    "ciliuml2announcementpolicies.cilium.io",
    "certificates.cert-manager.io",
    "clusterissuers.cert-manager.io",
    "clusterspiffeids.spire.spiffe.io",
    "clusterstaticentries.spire.spiffe.io",
    "clusterfederatedtrustdomains.spire.spiffe.io",
  ])
}
