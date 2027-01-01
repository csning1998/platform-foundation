output "helm_release_metadata" {
  description = "Basic metadata of the Harbor Helm release."
  value = {
    name        = helm_release.harbor.metadata.name
    version     = helm_release.harbor.metadata.version
    app_version = helm_release.harbor.metadata.app_version
    revision    = helm_release.harbor.metadata.revision
    status      = helm_release.harbor.status
  }
}

output "ca_bundle_secret_name" {
  description = "Name of the Kubernetes Secret holding the custom CA bundle, or null when unset."
  value       = var.ca_bundle == null ? null : kubernetes_secret_v1.harbor_ca_bundle[0].metadata[0].name
}
