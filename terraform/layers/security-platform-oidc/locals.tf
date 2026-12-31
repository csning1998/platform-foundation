locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    platform_vault_downstream_frontend = data.terraform_remote_state.platform_vault_downstream_frontend.outputs
    security_vault_downstream_tenants  = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    security_vault_downstream_pki      = data.terraform_remote_state.security_vault_downstream_pki.outputs
    platform_harbor_upstream_frontend  = data.terraform_remote_state.platform_harbor_upstream_frontend.outputs
    platform_cilium_hubble             = data.terraform_remote_state.platform_cilium_hubble.outputs
    provision_cilium_hubble            = data.terraform_remote_state.provision_cilium_hubble.outputs
    security_keycloak_oidc             = data.terraform_remote_state.security_keycloak_oidc.outputs
  }

  downstream_kv_paths  = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths
  oidc_client_paths    = local.state.security_vault_downstream_tenants.foundation_vault_path.oidc_client_paths
  hubble_ui_addon_path = local.state.security_vault_downstream_tenants.foundation_vault_path.addon_paths.hubble_ui

  downstream_vault = {
    endpoint = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.address
    fqdn     = "https://${local.state.security_vault_downstream_tenants.foundation_pki.map["vault-downstream-frontend"].dns_san[0]}"
  }

  terraform_operator_subject = { service = "vault-downstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]

  keycloak_oidc_issuer    = local.state.security_keycloak_oidc.keycloak_issuer_url
  harbor_oidc_client_id   = local.state.security_vault_downstream_tenants.foundation_pki.map["harbor-upstream-frontend"].oidc_client.client_id
  vault_oidc_client_id    = "vault-infra"
  vault_allowed_roles_csv = "admin,auditor,developer"

  cilium_hubble_kubeconfig   = yamldecode(base64decode(ephemeral.vault_kv_secret_v2.cilium_hubble.data["content_b64"]))
  cilium_hubble_cluster_info = local.cilium_hubble_kubeconfig.clusters[0].cluster
  cilium_hubble_user_info    = local.cilium_hubble_kubeconfig.users[0].user

  cilium_hubble_api_server_connection = {
    host               = local.cilium_hubble_cluster_info.server
    ca_cert            = base64decode(local.cilium_hubble_cluster_info["certificate-authority-data"])
    client_certificate = base64decode(local.cilium_hubble_user_info["client-certificate-data"])
    client_key         = base64decode(local.cilium_hubble_user_info["client-key-data"])
  }
}
