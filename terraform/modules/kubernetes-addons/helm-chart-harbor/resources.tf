
resource "kubernetes_namespace_v1" "harbor" {
  count = var.helm_config.create_namespace ? 1 : 0

  metadata {
    name = var.helm_config.namespace
  }
}

resource "kubernetes_secret_v1" "harbor_ca_bundle" {
  count      = var.ca_bundle == null ? 0 : 1
  depends_on = [kubernetes_namespace_v1.harbor]

  metadata {
    name      = var.ca_bundle.name
    namespace = var.helm_config.namespace
  }

  data = {
    "ca.crt" = var.ca_bundle.content
  }
}
