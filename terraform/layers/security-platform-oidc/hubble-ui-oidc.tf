
resource "kubernetes_manifest" "hubble_ui_oidc_secret" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "external-secrets.io/v1"
    kind       = "ExternalSecret"
    metadata = {
      name      = "hubble-ui-oidc-auth"
      namespace = var.oauth2_proxy_config.namespace
    }
    spec = {
      refreshInterval = "1h"
      secretStoreRef = {
        kind = "ClusterSecretStore"
        name = "downstream-vault"
      }
      target = {
        name = "hubble-ui-oidc-auth"
      }
      data = [
        { secretKey = "client-id", remoteRef = { key = "${local.state.security_vault_downstream_tenants.foundation_vault_path.oidc_client_base_path}/hubble-ui", property = "client_id" } },
        { secretKey = "client-secret", remoteRef = { key = "${local.state.security_vault_downstream_tenants.foundation_vault_path.oidc_client_base_path}/hubble-ui", property = "client_secret" } },
        { secretKey = "cookie-secret", remoteRef = { key = local.hubble_ui_addon_path, property = "cookie_secret" } },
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

resource "kubernetes_config_map_v1" "hubble_ui_oidc_ca" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = "hubble-ui-oidc-ca"
    namespace = var.oauth2_proxy_config.namespace
  }

  data = {
    "ca.crt" = local.state.security_vault_downstream_pki.trust_bundle_pem
  }
}

module "helm_chart_oauth2_proxy" {
  source = "../../modules/kubernetes-addons/helm-chart-oauth2-proxy"

  depends_on = [
    kubernetes_manifest.hubble_ui_oidc_secret,
    kubernetes_config_map_v1.hubble_ui_oidc_ca,
  ]

  helm_config = {
    chart_repository = var.oauth2_proxy_config.chart_repository
    version          = var.oauth2_proxy_config.chart_version
    release_name     = "hubble-ui-oauth2-proxy"
    namespace        = var.oauth2_proxy_config.namespace
  }

  proxy_config = {
    existing_secret_name = "hubble-ui-oidc-auth"
    oidc_issuer_url      = local.keycloak_oidc_issuer
    redirect_url         = "https://${local.state.provision_cilium_hubble.hubble_ui.hostname}/oauth2/callback"
    upstreams            = ["http://hubble-ui.kube-system.svc.cluster.local:80"]
    provider_ca_config_map = {
      name = kubernetes_config_map_v1.hubble_ui_oidc_ca.metadata[0].name
    }
  }
}

resource "kubernetes_manifest" "hubble_ui_route" {
  depends_on = [module.helm_chart_oauth2_proxy]

  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "hubble-ui-oidc"
      namespace = var.oauth2_proxy_config.namespace
    }
    spec = {
      parentRefs = [{ name = "hubble-ui" }]
      hostnames  = [local.state.provision_cilium_hubble.hubble_ui.hostname]
      rules = [{
        backendRefs = [{
          name = module.helm_chart_oauth2_proxy.release.service_name
          port = module.helm_chart_oauth2_proxy.release.service_port
        }]
      }]
    }
  }
}
