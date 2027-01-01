
locals {
  spire_child_metrics_vip          = local.state.platform_spire_child.spire_child_endpoints.metrics_vip
  spire_child_metrics_service_name = "${local.spire_child_chart.internal_server_service}-metrics"
  spire_child_metrics_port         = 9988
  spire_child_metrics_source_cidrs = var.observability_config.scraper_cidrs

  spire_child_metrics_service_labels = {
    "io.kubernetes.service.namespace" = local.spire_child_chart.server_namespace
    "io.kubernetes.service.name"      = local.spire_child_metrics_service_name
  }

  # This selector matches StatefulSet spire-internal-server selector.matchLabels to exclude the test-connection pod.
  spire_child_metrics_pod_selector = {
    "app.kubernetes.io/name"      = "internal-server"
    "app.kubernetes.io/instance"  = helm_release.spire_nested.name
    "app.kubernetes.io/component" = "server"
  }
}

# Dedicated Cilium IP pool and L2 announcement policy publish the child SPIRE Prometheus HTTP endpoint.
resource "kubernetes_manifest" "metrics_ip_pool" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata   = { name = "${local.spire_child_cluster_name}-metrics" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_metrics_service_labels }
      blocks          = [{ cidr = "${local.spire_child_metrics_vip}/32" }]
    }
  }
}

resource "kubernetes_manifest" "metrics_l2_announcement" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata   = { name = "${local.spire_child_cluster_name}-metrics" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_metrics_service_labels }
      loadBalancerIPs = true
    }
  }
}

# This Service exposes plain HTTP /metrics (9988/tcp) restricted to the observability scraper subnet.
resource "kubernetes_service_v1" "metrics" {
  depends_on = [
    kubernetes_manifest.metrics_ip_pool,
    kubernetes_manifest.metrics_l2_announcement,
    helm_release.spire_nested,
  ]

  metadata {
    name      = local.spire_child_metrics_service_name
    namespace = kubernetes_namespace_v1.spire_server.metadata[0].name
    annotations = {
      "lbipam.cilium.io/ips" = local.spire_child_metrics_vip
    }
  }

  spec {
    type                        = "LoadBalancer"
    external_traffic_policy     = "Cluster"
    load_balancer_source_ranges = local.spire_child_metrics_source_cidrs
    selector                    = local.spire_child_metrics_pod_selector

    port {
      name        = "prom"
      port        = local.spire_child_metrics_port
      target_port = "prom"
      protocol    = "TCP"
    }
  }
}
