
output "certificate" {
  description = "Issued Certificate Secret name and namespace."
  value = {
    secret_name = kubernetes_manifest.certificate.manifest.spec.secretName
    namespace   = kubernetes_manifest.certificate.manifest.metadata.namespace
    issuer_ref  = kubernetes_manifest.certificate.manifest.spec.issuerRef
  }
}

# Transitional Expand-Contract shims; removed after layer callers migrate.
output "secret_name" {
  description = "Deprecated flat Secret name superseded by certificate.secret_name."
  value       = kubernetes_manifest.certificate.manifest.spec.secretName
}

output "namespace" {
  description = "Deprecated flat namespace superseded by certificate.namespace."
  value       = kubernetes_manifest.certificate.manifest.metadata.namespace
}
