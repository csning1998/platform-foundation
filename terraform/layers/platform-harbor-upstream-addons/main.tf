
module "vault_auth_harbor" {
  source = "../../modules/vault-provisioning/vault-generic-kubernetes-auth"

  cluster_name = local.harbor_cluster_name
  pki_config = {
    mount_path         = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.path
    role_name          = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.leaf_roles[local.harbor_endpoint.pki_key].name
    issuer_policy_name = local.terraform_operator.cluster_issuer_policy
  }
  external_secrets_config = {
    kv_paths    = [local.downstream_kv_paths["harbor-upstream"]["frontend"].app]
    policy_name = local.terraform_operator.external_secrets_policy
  }
}

# Existing states must run terraform state rm on module.vault_auth_harbor.vault_pki_secret_backend_role.cluster_issuer[0]
# before apply to keep the shared Vault PKI role owned by security-vault-downstream-pki.

data "kubernetes_config_map_v1" "root_ca" {
  metadata {
    name      = "kube-root-ca.crt"
    namespace = "kube-system"
  }
}

module "helm_chart_local_path_provisioner" {
  source = "../../modules/kubernetes-addons/helm-chart-local-path-provisioner"

  helm_config = {
    chart_repository = var.harbor_addon_config.local_path_provisioner_repository
    version          = var.harbor_addon_config.local_path_provisioner_chart_version
  }
  storage_config = {
    node_path      = var.harbor_addon_config.local_path_node_path
    default_class  = true
    reclaim_policy = "Retain"
  }
}

# cert-manager and External Secrets CRDs and webhooks are guaranteed ready by platform-harbor-upstream-operators.
module "manifest_vault_token_reviewer" {
  source = "../../modules/kubernetes-addons/manifest-vault-token-reviewer"

  api_server_connection = {
    host    = "https://${local.harbor_endpoint.service_vip}:6443"
    ca_cert = data.kubernetes_config_map_v1.root_ca.data["ca.crt"]
  }
  token_review_config = {
    auth_path = module.vault_auth_harbor.cluster_issuer.auth_path
    delegator_subjects = [
      {
        name      = module.vault_auth_harbor.cluster_issuer.service_account
        namespace = module.vault_auth_harbor.cluster_issuer.namespace
      },
      {
        name      = module.vault_auth_harbor.external_secrets.service_account
        namespace = module.vault_auth_harbor.external_secrets.namespace
      }
    ]
  }
}

module "manifest_cluster_issuer" {
  source     = "../../modules/kubernetes-addons/manifest-cluster-issuer"
  depends_on = [module.manifest_vault_token_reviewer]

  vault_config = {
    address   = local.vault_downstream_url
    auth_path = module.manifest_vault_token_reviewer.auth_config.auth_path
    ca_cert   = file(local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path)
  }
  issuer_config = module.vault_auth_harbor.cluster_issuer
}

resource "kubernetes_service_account_v1" "external_secrets_vault" {
  metadata {
    name      = module.vault_auth_harbor.external_secrets.service_account
    namespace = module.vault_auth_harbor.external_secrets.namespace
  }
}

resource "kubernetes_manifest" "downstream_vault_store" {
  depends_on = [module.manifest_vault_token_reviewer]

  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ClusterSecretStore"
    metadata   = { name = "downstream-vault" }
    spec = {
      provider = {
        vault = {
          server   = local.vault_downstream_url
          path     = module.vault_auth_harbor.external_secrets.kv_mount_path
          version  = "v2"
          caBundle = base64encode(file(local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path))
          auth = {
            kubernetes = {
              mountPath = module.vault_auth_harbor.cluster_issuer.auth_path
              role      = module.vault_auth_harbor.external_secrets.role_name
              serviceAccountRef = {
                name      = kubernetes_service_account_v1.external_secrets_vault.metadata[0].name
                namespace = kubernetes_service_account_v1.external_secrets_vault.metadata[0].namespace
              }
            }
          }
        }
      }
    }
  }
}

resource "kubernetes_namespace_v1" "harbor" {
  metadata {
    name = var.harbor_addon_config.namespace
  }
}

resource "kubernetes_manifest" "harbor_admin_password" {
  depends_on = [kubernetes_manifest.downstream_vault_store, kubernetes_namespace_v1.harbor]

  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ExternalSecret"
    metadata = {
      name      = "harbor-admin-password"
      namespace = kubernetes_namespace_v1.harbor.metadata[0].name
    }
    spec = {
      refreshInterval = "1h"
      secretStoreRef  = { kind = "ClusterSecretStore", name = "downstream-vault" }
      target          = { name = "harbor-admin-password" }
      data = [
        {
          secretKey = "HARBOR_ADMIN_PASSWORD"
          remoteRef = {
            key      = local.downstream_kv_paths["harbor-upstream"]["frontend"].app
            property = "harbor_upstream_admin_password"
          }
        }
      ]
    }
  }

  wait {
    condition {
      type   = "Ready"
      status = "True"
    }
  }
}

resource "kubernetes_manifest" "harbor_core_secret_key" {
  depends_on = [kubernetes_manifest.downstream_vault_store, kubernetes_namespace_v1.harbor]

  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ExternalSecret"
    metadata = {
      name      = "harbor-core-secret-key"
      namespace = kubernetes_namespace_v1.harbor.metadata[0].name
    }
    spec = {
      refreshInterval = "1h"
      secretStoreRef  = { kind = "ClusterSecretStore", name = "downstream-vault" }
      target          = { name = "harbor-core-secret-key" }
      data = [
        {
          secretKey = "secretKey"
          remoteRef = {
            key      = local.downstream_kv_paths["harbor-upstream"]["frontend"].app
            property = "harbor_upstream_secret_key"
          }
        }
      ]
    }
  }

  wait {
    condition {
      type   = "Ready"
      status = "True"
    }
  }
}

module "manifest_certificate" {
  source     = "../../modules/kubernetes-addons/manifest-certificate"
  depends_on = [kubernetes_namespace_v1.harbor]

  certificate_config = {
    name             = "harbor-tls"
    namespace        = kubernetes_namespace_v1.harbor.metadata[0].name
    common_name      = local.harbor_endpoint.fqdn
    dns_names        = local.harbor_pki_entry.dns_san
    usages           = ["digital signature", "server auth"]
    private_key_size = 384
  }
  issuer_ref = module.manifest_cluster_issuer.cluster_issuer
}

module "helm_chart_harbor" {
  source = "../../modules/kubernetes-addons/helm-chart-harbor"
  depends_on = [
    module.helm_chart_local_path_provisioner,
    kubernetes_manifest.harbor_admin_password,
    kubernetes_manifest.harbor_core_secret_key,
    module.manifest_certificate,
  ]

  helm_config = {
    chart_repository = var.harbor_addon_config.harbor_repository
    version          = var.harbor_addon_config.harbor_chart_version
    namespace        = kubernetes_namespace_v1.harbor.metadata[0].name
    timeout          = var.harbor_addon_config.timeout
    create_namespace = false
  }

  harbor_config = {
    hostname                       = local.harbor_endpoint.fqdn
    notary_prefix                  = var.harbor_addon_config.notary_prefix
    existing_secret_admin_password = "harbor-admin-password"
    existing_secret_secret_key     = "harbor-core-secret-key"
    dns_sans                       = local.harbor_pki_entry.dns_san
    enable_trivy                   = var.harbor_addon_config.enable_trivy
  }

  expose_config = {
    type            = "clusterIP"
    tls_enabled     = true
    tls_secret_name = module.manifest_certificate.certificate.secret_name
  }

  persistence_config = {
    enabled = true
  }

  ca_bundle = {
    name        = "harbor-ca-bundle"
    content     = local.state.security_vault_downstream_pki.trust_bundle_pem
    secret_name = "harbor-ca-bundle"
  }
}

resource "kubernetes_service_v1" "harbor_vip" {
  depends_on = [module.helm_chart_harbor]

  metadata {
    name      = "harbor-vip"
    namespace = kubernetes_namespace_v1.harbor.metadata[0].name
  }

  spec {
    type         = "ClusterIP"
    external_ips = [local.harbor_endpoint.service_vip]

    selector = {
      app       = "harbor"
      release   = "harbor"
      component = "nginx"
    }

    port {
      name        = "http"
      port        = 80
      target_port = 8080
      protocol    = "TCP"
    }

    port {
      name        = "https"
      port        = 443
      target_port = 8443
      protocol    = "TCP"
    }
  }
}
