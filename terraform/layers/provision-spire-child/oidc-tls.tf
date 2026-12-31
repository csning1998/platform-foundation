# Issues and rotates the OIDC discovery TLS Secret inside the cluster so private keys stay out of state.
locals {
  downstream_vault = {
    address = local.state.security_vault_downstream_tenants.vault_downstream_url
    ca_cert = file(local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path)
  }

  spire_child_api_server_callback = {
    host    = local.spire_child_api_server_vip_url
    ca_cert = data.kubernetes_config_map_v1.root_ca.data["ca.crt"]
  }
}

module "vault_auth_spire_child" {
  source    = "../../modules/vault-provisioning/vault-generic-kubernetes-auth"
  providers = { vault = vault.downstream }

  cluster_name = local.spire_child_cluster_name
  kubernetes_identity_config = {
    cluster_issuer_name            = local.spire_child_chart.cluster_issuer_name
    cert_manager_namespace         = local.spire_child_chart.cert_manager_namespace
    cluster_issuer_service_account = local.spire_child_chart.cluster_issuer_sa
  }
  pki_config = {
    mount_path         = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.path
    role_name          = vault_pki_secret_backend_role.oidc_discovery.name
    issuer_policy_name = local.terraform_operator.cluster_issuer_policy
  }
  external_secrets_config = null
}

module "manifest_vault_token_reviewer" {
  source     = "../../modules/kubernetes-addons/manifest-vault-token-reviewer"
  depends_on = [ephemeral.talos_cluster_health.this]
  providers  = { vault = vault.downstream }

  api_server_connection = local.spire_child_api_server_callback
  token_review_config = {
    auth_path = module.vault_auth_spire_child.cluster_issuer.auth_path
    delegator_subjects = [
      {
        name      = module.vault_auth_spire_child.cluster_issuer.service_account
        namespace = module.vault_auth_spire_child.cluster_issuer.namespace
      },
    ]
  }
}

module "manifest_cluster_issuer" {
  source     = "../../modules/kubernetes-addons/manifest-cluster-issuer"
  depends_on = [module.manifest_vault_token_reviewer]

  vault_config = {
    address   = local.downstream_vault.address
    auth_path = module.manifest_vault_token_reviewer.auth_config.auth_path
    ca_cert   = local.downstream_vault.ca_cert
  }
  issuer_config = {
    name            = module.vault_auth_spire_child.cluster_issuer.name
    namespace       = module.vault_auth_spire_child.cluster_issuer.namespace
    service_account = module.vault_auth_spire_child.cluster_issuer.service_account
    vault_role_name = module.vault_auth_spire_child.cluster_issuer.vault_role_name
    pki_role_name   = vault_pki_secret_backend_role.oidc_discovery.name
    pki_mount_path  = module.vault_auth_spire_child.cluster_issuer.pki_mount_path
    issue_path      = module.vault_auth_spire_child.cluster_issuer.issue_path
  }
}

module "manifest_certificate_oidc_discovery" {
  source     = "../../modules/kubernetes-addons/manifest-certificate"
  depends_on = [module.manifest_cluster_issuer, kubernetes_namespace_v1.spire_server]

  certificate_config = {
    name         = local.spire_child_chart.oidc_tls_secret
    namespace    = kubernetes_namespace_v1.spire_server.metadata[0].name
    common_name  = local.state.platform_spire_child.foundation_pki.map["spire-child"].dns_san[0]
    dns_names    = local.state.platform_spire_child.foundation_pki.map["spire-child"].dns_san
    ip_addresses = [local.spire_child_oidc_vip]
    usages       = ["digital signature", "server auth"]
  }
  issuer_ref = module.manifest_cluster_issuer.cluster_issuer
}
