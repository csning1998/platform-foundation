
locals {
  downstream_vault = {
    address = local.state.security_vault_downstream_tenants.vault_downstream_url
    ca_cert = file(local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path)
  }

  # This block derives unauthenticated VIP and cluster CA facts directly to bypass ephemeral kubeconfig limitations.
  cilium_hubble_api_server_callback = {
    host    = "https://${local.foundation_infrastructure_map[local.cilium_cluster_name].service_vip_config.vip}:6443"
    ca_cert = data.kubernetes_config_map_v1.root_ca.data["ca.crt"]
  }
}

# This data source waits for cluster health to prevent provider OpenAPI timeouts against a converging API server.
data "kubernetes_config_map_v1" "root_ca" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = "kube-root-ca.crt"
    namespace = "kube-system"
  }
}

# Cilium, cert-manager, External Secrets, and Flux2 CRDs and webhooks are guaranteed ready by platform-cilium-hubble-operators.
module "manifest_vault_token_reviewer" {
  source     = "../../modules/kubernetes-addons/manifest-vault-token-reviewer"
  depends_on = [ephemeral.talos_cluster_health.this]
  providers  = { vault = vault.downstream }

  api_server_connection = local.cilium_hubble_api_server_callback
  token_review_config = {
    auth_path = local.cilium_hubble_cluster_issuer.auth_path
    delegator_subjects = [
      {
        name      = local.cilium_hubble_cluster_issuer.service_account
        namespace = local.cilium_hubble_cluster_issuer.namespace
      },
      {
        name      = local.cilium_hubble_mesh_issuer.service_account
        namespace = local.cilium_hubble_mesh_issuer.namespace
      },
      {
        name      = local.cilium_hubble_external_secrets.service_account
        namespace = local.cilium_hubble_external_secrets.namespace
      }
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
  issuer_config = local.cilium_hubble_cluster_issuer
}

module "manifest_mesh_cluster_issuer" {
  source     = "../../modules/kubernetes-addons/manifest-cluster-issuer"
  depends_on = [module.manifest_vault_token_reviewer]

  vault_config = {
    address   = local.downstream_vault.address
    auth_path = module.manifest_vault_token_reviewer.auth_config.auth_path
    ca_cert   = local.downstream_vault.ca_cert
  }
  issuer_config = {
    name            = local.cilium_hubble_mesh_issuer.name
    namespace       = local.cilium_hubble_mesh_issuer.namespace
    service_account = local.cilium_hubble_mesh_issuer.service_account
    vault_role_name = local.cilium_hubble_mesh_issuer.auth_role_name
    pki_role_name   = local.cilium_hubble_mesh_issuer.pki_role_name
    pki_mount_path  = local.cilium_hubble_mesh_issuer.pki_mount_path
    issue_path      = local.cilium_hubble_mesh_issuer.issue_path
  }
}

# This module issues mTLS Secrets mounted by Hubble server and relay from the mesh ClusterIssuer to match cilium-mesh-ca.
module "manifest_certificate" {
  source   = "../../modules/kubernetes-addons/manifest-certificate"
  for_each = local.state.platform_cilium_hubble.hubble_tls_certificates

  certificate_config = {
    name        = each.key
    namespace   = each.value.namespace
    common_name = each.value.common_name
    dns_names   = each.value.dns_names
    usages      = each.value.usages
  }
  issuer_ref = module.manifest_mesh_cluster_issuer.cluster_issuer
}

resource "kubernetes_service_account_v1" "external_secrets_vault" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = local.cilium_hubble_external_secrets.service_account
    namespace = local.cilium_hubble_external_secrets.namespace
  }
}

resource "kubernetes_manifest" "downstream_vault_store" {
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
          path     = local.cilium_hubble_external_secrets.kv_mount_path
          version  = "v2"
          caBundle = base64encode(local.downstream_vault.ca_cert)
          auth = {
            kubernetes = {
              mountPath = local.cilium_hubble_cluster_issuer.auth_path
              role      = local.cilium_hubble_external_secrets.role_name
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
