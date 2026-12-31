
locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
    security_vault_downstream_tenants  = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    security_vault_downstream_pki      = data.terraform_remote_state.security_vault_downstream_pki.outputs
    platform_harbor_upstream_frontend  = data.terraform_remote_state.platform_harbor_upstream_frontend.outputs
    platform_harbor_upstream_operators = data.terraform_remote_state.platform_harbor_upstream_operators.outputs
  }

  terraform_operator_subject = { service = "harbor-upstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
  vault_downstream_url       = local.state.security_vault_downstream_tenants.vault_downstream_url
  downstream_kv_paths        = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths

  harbor_runtime       = local.state.platform_harbor_upstream_frontend.runtime
  harbor_endpoint      = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint
  harbor_cluster_name  = local.state.foundation_libvirt_resources.foundation_topology.identity["harbor-upstream"]["frontend"].cluster_name
  harbor_pki_entry     = local.state.foundation_libvirt_resources.foundation_pki.map[local.harbor_endpoint.pki_key]
  harbor_kubeconfig_kv = local.harbor_runtime.name == "rke2" ? local.state.platform_harbor_upstream_frontend.rke2_cluster.kubeconfig_kv : local.state.platform_harbor_upstream_frontend.talos_cluster.kubeconfig_kv

  harbor_kubeconfig   = yamldecode(base64decode(ephemeral.vault_kv_secret_v2.harbor_cluster.data["content_b64"]))
  harbor_cluster_info = local.harbor_kubeconfig.clusters[0].cluster
  harbor_user_info    = local.harbor_kubeconfig.users[0].user

  harbor_api_server_connection = {
    host               = local.harbor_cluster_info.server
    ca_cert            = base64decode(local.harbor_cluster_info["certificate-authority-data"])
    client_certificate = base64decode(local.harbor_user_info["client-certificate-data"])
    client_key         = base64decode(local.harbor_user_info["client-key-data"])
  }

  harbor_node_ips = local.harbor_runtime.name == "rke2" ? local.state.platform_harbor_upstream_frontend.rke2_cluster.node_ips : local.state.platform_harbor_upstream_frontend.talos_cluster.node_ips
}
