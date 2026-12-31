
output "configuration" {
  description = "Structured summary of the applied FelixConfiguration settings."
  value = {
    name                   = var.felix_config.name
    remove_external_routes = var.felix_config.remove_external_routes
  }
  depends_on = [kubectl_manifest.main]
}
