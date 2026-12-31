
resource "helm_release" "reloader" {
  count = var.reloader_config.enabled ? 1 : 0

  name             = "reloader"
  repository       = var.helm_config.chart_repository
  chart            = "reloader"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = var.helm_config.create_namespace
  timeout          = var.helm_config.timeout

  values = [
    yamlencode({
      reloader = {
        watchGlobally = var.reloader_config.watch_globally
        logLevel      = var.reloader_config.log_level
        rbac = {
          enabled = var.reloader_config.rbac_enabled
        }
      }
    })
  ]
}
