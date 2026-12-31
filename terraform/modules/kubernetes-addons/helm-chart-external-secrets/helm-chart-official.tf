
# The platform consumes ExternalSecret and ClusterSecretStore alone. Other CRDs remain disabled.
locals {
  external_secrets_values = [yamlencode({
    installCRDs = true
    crds = {
      createClusterExternalSecret = false
      createSecretStore           = false
      createClusterGenerator      = false
      createClusterPushSecret     = false
      createPushSecret            = false
    }
    processClusterExternalSecret = false
    processSecretStore           = false
    processClusterGenerator      = false
    processClusterPushSecret     = false
    processPushSecret            = false
  })]
}

# The chart renders to a manifest, since Talos applies the manifest at bootstrap before the API server exists.
data "helm_template" "external_secrets" {
  count = var.helm_config.mode == "template" ? 1 : 0

  name         = "external-secrets"
  namespace    = var.helm_config.namespace
  chart        = "${var.helm_config.chart_repository}/external-secrets"
  version      = var.helm_config.version
  kube_version = var.helm_config.kubernetes_version
  values       = local.external_secrets_values
}

resource "helm_release" "external_secrets" {
  count = var.helm_config.mode == "release" ? 1 : 0

  name             = "external-secrets"
  repository       = var.helm_config.chart_repository
  chart            = "external-secrets"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = true
  wait             = var.helm_config.wait
  wait_for_jobs    = var.helm_config.wait
  timeout          = var.helm_config.timeout
  values           = local.external_secrets_values
}
