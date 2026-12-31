
output "certificate" {
  description = "Issued Certificate Secret name and namespace."
  value = {
    secret_name = kubernetes_manifest.certificate.manifest.spec.secretName
    namespace   = kubernetes_manifest.certificate.manifest.metadata.namespace
    issuer_ref  = kubernetes_manifest.certificate.manifest.spec.issuerRef
  }
}
