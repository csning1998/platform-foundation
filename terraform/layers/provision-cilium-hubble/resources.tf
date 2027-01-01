
resource "kubernetes_namespace_v1" "platform_lb" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name = "${local.foundation_owner_code}-l2-announcement"
  }
}

# Dedicated IP pools let Cilium L2 announcements advertise frontend VIPs on the local segment.
resource "kubernetes_manifest" "lb_ip_pool" {
  # A pool without blocks has no address to serve.
  count = length(local.fronted_segments) > 0 ? 1 : 0

  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata = {
      name = "${local.foundation_owner_code}-catalog"
    }
    spec = {
      serviceSelector = {
        matchLabels = merge(local.l2_announcement_label, {
          "io.kubernetes.service.namespace" = kubernetes_namespace_v1.platform_lb.metadata[0].name
        })
      }
      blocks = [
        for key, seg in local.fronted_segments : { cidr = "${seg.service_vip_config.vip}/32" }
      ]
    }
  }
}

resource "kubernetes_manifest" "l2_announcement_policy" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata = {
      name = "${local.foundation_owner_code}-catalog"
    }
    spec = {
      serviceSelector = {
        matchLabels = merge(local.l2_announcement_label, {
          "io.kubernetes.service.namespace" = kubernetes_namespace_v1.platform_lb.metadata[0].name
        })
      }
      loadBalancerIPs = true
    }
  }
}

# Selector-less Services rely on matching Endpoints names and namespaces for backing addresses.
resource "kubernetes_service_v1" "catalog" {
  depends_on = [ephemeral.talos_cluster_health.this]

  for_each = local.fronted_segments

  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.platform_lb.metadata[0].name
    labels    = local.l2_announcement_label
    annotations = {
      "io.cilium/lb-ipam-ips" = each.value.service_vip_config.vip
    }
  }

  spec {
    type = "LoadBalancer"

    dynamic "port" {
      for_each = each.value.service_vip_config.ports
      content {
        name        = port.key
        port        = port.value.frontend_port
        target_port = port.value.backend_port
        protocol    = "TCP"
      }
    }
  }

  # This precondition prevents uninformative API server validation failures during resource apply operations.
  lifecycle {
    precondition {
      condition = alltrue([
        for port_name in keys(each.value.service_vip_config.ports) :
        can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", port_name)) && length(port_name) <= 15
      ])
      error_message = "Catalog port keys for '${each.key}' must be valid IANA_SVC_NAMEs (lowercase, <= 15 characters, containing a letter)."
    }
  }
}

resource "kubernetes_endpoints_v1" "catalog" {
  depends_on = [ephemeral.talos_cluster_health.this]

  for_each = local.fronted_segments

  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.platform_lb.metadata[0].name
  }

  subset {
    dynamic "address" {
      for_each = each.value.backend_servers
      content {
        ip       = address.value.ip
        hostname = address.value.name
      }
    }

    dynamic "port" {
      for_each = each.value.service_vip_config.ports
      content {
        name     = port.key
        port     = port.value.backend_port
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_manifest" "clustermesh_ip_pool" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata = {
      name = "${local.foundation_owner_code}-clustermesh-apiserver"
    }
    spec = {
      serviceSelector = {
        matchLabels = {
          "io.kubernetes.service.namespace" = "kube-system"
          "io.kubernetes.service.name"      = "clustermesh-apiserver"
        }
      }
      blocks = [{ cidr = "${local.clustermesh_apiserver_vip}/32" }]
    }
  }
}

resource "kubernetes_manifest" "clustermesh_l2_announcement_policy" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata = {
      name = "${local.foundation_owner_code}-clustermesh-apiserver"
    }
    spec = {
      serviceSelector = {
        matchLabels = {
          "io.kubernetes.service.namespace" = "kube-system"
          "io.kubernetes.service.name"      = "clustermesh-apiserver"
        }
      }
      loadBalancerIPs = true
    }
  }
}
