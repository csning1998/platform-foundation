
# Hubble UI ingress provides the Gateway API VIP, namespace, TLS Certificate, and Gateway; OIDC auth and HTTPRoute live in security-platform-oidc.
locals {
  service_labels = { "io.kubernetes.service.namespace" = var.hubble_ui_config.namespace }

  gateway_name = "hubble-ui"
  tls_secret   = "hubble-ui-tls"
}

# Cilium IP pool targets dynamically named Gateway LoadBalancer services by namespace selector.
resource "kubernetes_manifest" "ip_pool" {
  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata   = { name = var.gateway_config.lb_policy_name }
    spec = {
      serviceSelector = { matchLabels = local.service_labels }
      blocks          = [{ cidr = "${var.hubble_ui_config.gateway_vip}/32" }]
    }
  }
}

resource "kubernetes_manifest" "l2_announcement" {
  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata   = { name = var.gateway_config.lb_policy_name }
    spec = {
      serviceSelector = { matchLabels = local.service_labels }
      loadBalancerIPs = true
    }
  }
}

resource "kubernetes_namespace_v1" "hubble_ui" {
  metadata {
    name = var.hubble_ui_config.namespace
  }
}

resource "kubernetes_manifest" "certificate" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = local.tls_secret
      namespace = kubernetes_namespace_v1.hubble_ui.metadata[0].name
    }
    spec = {
      secretName = local.tls_secret
      dnsNames   = [var.hubble_ui_config.hostname]
      issuerRef  = var.gateway_config.issuer_ref
      privateKey = {
        algorithm      = "ECDSA"
        size           = 256
        rotationPolicy = "Always"
      }
    }
  }

  # This wait block holds for Ready before Gateway binds the issued TLS Secret.
  wait {
    condition {
      type   = "Ready"
      status = "True"
    }
  }
}

resource "kubernetes_manifest" "gateway" {
  depends_on = [
    kubernetes_manifest.certificate,
    kubernetes_manifest.ip_pool,
    kubernetes_manifest.l2_announcement,
  ]

  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "Gateway"
    metadata = {
      name      = local.gateway_name
      namespace = kubernetes_namespace_v1.hubble_ui.metadata[0].name
    }
    spec = {
      gatewayClassName = var.gateway_config.class_name
      listeners = [{
        name     = "https"
        protocol = "HTTPS"
        port     = 443
        hostname = var.hubble_ui_config.hostname
        tls = {
          mode            = "Terminate"
          certificateRefs = [{ kind = "Secret", name = local.tls_secret }]
        }
        allowedRoutes = { namespaces = { from = "Same" } }
      }]
    }
  }

  # This wait block holds for the Cilium Gateway API controller to program the VIP.
  wait {
    condition {
      type   = "Programmed"
      status = "True"
    }
  }
}

