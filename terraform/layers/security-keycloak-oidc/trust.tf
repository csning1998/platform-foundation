# This data source waits for cluster health to avoid provider OpenAPI timeouts while the API server converges.
data "kubernetes_config_map_v1" "root_ca" {
  count = local.is_runtime_talos ? 1 : 0

  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = "kube-root-ca.crt"
    namespace = "kube-system"
  }
}

# cert-manager and External Secrets CRDs and webhooks are guaranteed ready by platform-keycloak-frontend-operators.
module "manifest_vault_token_reviewer" {
  count = local.is_runtime_talos ? 1 : 0

  source     = "../../modules/kubernetes-addons/manifest-vault-token-reviewer"
  depends_on = [ephemeral.talos_cluster_health.this]
  providers  = { vault = vault.downstream }

  api_server_connection = local.keycloak_api_server_callback
  token_review_config = {
    auth_path = local.keycloak_cluster_issuer.auth_path
    delegator_subjects = [
      {
        name      = local.keycloak_cluster_issuer.service_account
        namespace = local.keycloak_cluster_issuer.namespace
      },
      {
        name      = local.keycloak_external_secrets.service_account
        namespace = local.keycloak_external_secrets.namespace
      }
    ]
  }
}

module "manifest_cluster_issuer" {
  count = local.is_runtime_talos ? 1 : 0

  source     = "../../modules/kubernetes-addons/manifest-cluster-issuer"
  depends_on = [module.manifest_vault_token_reviewer]

  vault_config = {
    address   = local.downstream_vault.address
    auth_path = module.manifest_vault_token_reviewer[0].auth_config.auth_path
    ca_cert   = local.downstream_vault.ca_cert
  }
  issuer_config = local.keycloak_cluster_issuer
}

resource "kubernetes_service_account_v1" "external_secrets_vault" {
  count = local.is_runtime_talos ? 1 : 0

  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = local.keycloak_external_secrets.service_account
    namespace = local.keycloak_external_secrets.namespace
  }
}

resource "kubernetes_manifest" "downstream_vault_store" {
  count = local.is_runtime_talos ? 1 : 0

  depends_on = [
    ephemeral.talos_cluster_health.this,
    module.manifest_vault_token_reviewer,
  ]

  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ClusterSecretStore"
    metadata   = { name = "downstream-vault" }
    spec = {
      provider = {
        vault = {
          server   = local.downstream_vault.address
          path     = local.keycloak_external_secrets.kv_mount_path
          version  = "v2"
          caBundle = base64encode(local.downstream_vault.ca_cert)
          auth = {
            kubernetes = {
              mountPath = local.keycloak_cluster_issuer.auth_path
              role      = local.keycloak_external_secrets.role_name
              serviceAccountRef = {
                name      = kubernetes_service_account_v1.external_secrets_vault[0].metadata[0].name
                namespace = kubernetes_service_account_v1.external_secrets_vault[0].metadata[0].namespace
              }
            }
          }
        }
      }
    }
  }
}
