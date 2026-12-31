
output "cluster_issuer" {
  description = "ClusterIssuer reference attributes for consumer certificate manifests."
  value = {
    name  = kubernetes_manifest.cluster_issuer.object.metadata.name
    kind  = "ClusterIssuer"
    group = "cert-manager.io"
  }
}
