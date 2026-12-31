
resource "kubernetes_secret_v1" "harbor_ca_bundle" {
  count = var.ca_bundle == null ? 0 : 1

  metadata {
    name      = var.ca_bundle.name
    namespace = var.helm_config.namespace
  }

  data = {
    "ca.crt" = var.ca_bundle.content
  }
}
