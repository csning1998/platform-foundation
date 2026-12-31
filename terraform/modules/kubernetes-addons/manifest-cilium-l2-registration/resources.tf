
# This module uses a selector-less Service with EndpointSlice to comply with admission policies blocking externalIPs.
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

  dynamic "endpoint" {
    for_each = var.service_config.endpoint_addresses
    content {
      addresses = [endpoint.value]
    }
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
