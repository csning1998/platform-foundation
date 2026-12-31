mock_provider "kubectl" {}

run "preserves_external_routes_by_default" {
  command = plan

  assert {
    condition     = output.configuration.remove_external_routes == false
    error_message = "remove_external_routes must default to false to preserve external static routes."
  }

  assert {
    condition     = yamldecode(nonsensitive(kubectl_manifest.main.yaml_body)).spec.removeExternalRoutes == false
    error_message = "Manifest must render removeExternalRoutes: false."
  }
}
