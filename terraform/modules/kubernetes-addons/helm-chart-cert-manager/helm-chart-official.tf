
locals {
  cert_manager_values = [yamlencode({
    crds            = { enabled = true }
    startupapicheck = { enabled = var.helm_config.mode == "release" }
  })]
}

# The chart renders to a manifest, since Talos applies the manifest at bootstrap before the API server exists.
data "helm_template" "cert_manager" {
  count = var.helm_config.mode == "template" ? 1 : 0

  name         = "cert-manager"
  namespace    = var.helm_config.namespace
  chart        = "${var.helm_config.chart_repository}/cert-manager"
  version      = var.helm_config.version
  kube_version = var.helm_config.kubernetes_version
  values       = local.cert_manager_values
}

resource "helm_release" "cert_manager" {
  count = var.helm_config.mode == "release" ? 1 : 0

  name             = "cert-manager"
  repository       = var.helm_config.chart_repository
  chart            = "cert-manager"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = true
  wait             = var.helm_config.wait
  wait_for_jobs    = var.helm_config.wait
  timeout          = var.helm_config.timeout
  values           = local.cert_manager_values
}
