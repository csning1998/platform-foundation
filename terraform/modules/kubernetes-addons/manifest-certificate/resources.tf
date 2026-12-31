
# This resource blocks until Ready to ensure dependent workloads mount an already-issued Secret.
resource "kubernetes_manifest" "certificate" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = var.certificate_config.name
      namespace = var.certificate_config.namespace
    }
    spec = {
      secretName  = var.certificate_config.name
      commonName  = var.certificate_config.common_name
      dnsNames    = var.certificate_config.dns_names
      ipAddresses = var.certificate_config.ip_addresses
      usages      = var.certificate_config.usages
      duration    = var.certificate_config.duration
      renewBefore = var.certificate_config.renew_before
      issuerRef   = var.issuer_ref
      # cert-manager rotates a fresh P-256 key on renewal to satisfy vault-kubernetes-auth PKI role constraints.
      privateKey = {
        algorithm      = "ECDSA"
        size           = var.certificate_config.private_key_size
        rotationPolicy = "Always"
      }
    }
  }

  wait {
    condition {
      type   = "Ready"
      status = "True"
    }
  }
}
