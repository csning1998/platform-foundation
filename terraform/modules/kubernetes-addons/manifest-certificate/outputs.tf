
output "certificate" {
  description = "Issued Certificate Secret name, namespace, issuer reference, and ECDSA private key size."
  value = {
    secret_name      = kubernetes_manifest.certificate.manifest.spec.secretName
    namespace        = kubernetes_manifest.certificate.manifest.metadata.namespace
    issuer_ref       = kubernetes_manifest.certificate.manifest.spec.issuerRef
    private_key_size = kubernetes_manifest.certificate.manifest.spec.privateKey.size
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
