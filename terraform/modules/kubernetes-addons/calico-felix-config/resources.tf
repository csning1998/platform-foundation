resource "kubectl_manifest" "main" {
  yaml_body = yamlencode({
    apiVersion = "crd.projectcalico.org/v1"
    kind       = "FelixConfiguration"
    metadata = {
      name = var.felix_config.name
    }
    spec = {
      removeExternalRoutes = var.felix_config.remove_external_routes
    }
  })
}
