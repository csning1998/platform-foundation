# Selector-less Service paired with discovery.k8s.io/v1 EndpointSlice.
# external_ips and selector are intentionally omitted to comply with admission policies.
resource "kubernetes_service_v1" "main" {
  metadata {
    name        = var.service_config.name
    namespace   = var.service_config.namespace
    labels      = var.service_config.labels
    annotations = var.service_config.annotations
  }

  spec {
    type                = "LoadBalancer"
    load_balancer_class = var.service_config.load_balancer_class

    dynamic "port" {
      for_each = var.service_config.ports
      content {
        name        = port.value.name
        port        = port.value.port
        target_port = port.value.target_port
        protocol    = port.value.protocol
      }
    }
  }
}

resource "kubernetes_endpoint_slice_v1" "main" {
  metadata {
    name      = "${var.service_config.name}-slice"
    namespace = var.service_config.namespace
    labels = merge(var.service_config.labels, {
      "kubernetes.io/service-name"             = kubernetes_service_v1.main.metadata[0].name
      "endpointslice.kubernetes.io/managed-by" = var.service_config.managed_by
    })
  }

  address_type = "IPv4"

  endpoint {
    addresses = var.service_config.endpoint_addresses
  }

  dynamic "port" {
    for_each = var.service_config.ports
    content {
      name         = port.value.name
      port         = port.value.target_port
      protocol     = port.value.protocol
      app_protocol = port.value.app_protocol
    }
  }
}
