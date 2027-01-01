
output "inline_manifests" {
  description = "Rendered manifests for cluster.inlineManifests, keyed by manifest name. Empty when mode is release."
  value = var.helm_config.mode == "template" ? merge(
    { cilium = data.helm_template.cilium[0].manifest },
    local.gateway_api_enabled ? { "gateway-api" = data.http.gateway_api_crds[0].response_body } : {},
    var.clustermesh_config.enabled ? { "cilium-mesh-ca" = local.clustermesh_ca_manifest } : {}
  ) : {}
}

output "release" {
  description = "Installed Helm release metadata when mode is release, null when mode is template."
  value = var.helm_config.mode == "release" ? {
    name      = helm_release.cilium[0].name
    namespace = helm_release.cilium[0].namespace
    version   = helm_release.cilium[0].version
  } : null
}

output "hubble_tls" {
  description = "Hubble mTLS domains for PKI role allow-listing and P-256 certificate requests keyed by Secret name."
  value = {
    domains = var.hubble_config.enabled ? local.hubble_tls_domains : []
    certificates = var.hubble_config.enabled ? {
      for name, cert in local.hubble_tls_certificates : name => {
        namespace   = "kube-system"
        common_name = cert.common_name
        dns_names   = [cert.common_name]
        usages      = cert.usages
      }
    } : {}
  }
}

# Deprecated Expand-Contract aliases kept until Wave 4 layers migrate to hubble_tls.
output "hubble_tls_domains" {
  description = "Deprecated Expand-Contract alias for hubble_tls.domains."
  value       = var.hubble_config.enabled ? local.hubble_tls_domains : []
}

output "hubble_tls_certificates" {
  description = "Deprecated Expand-Contract alias for hubble_tls.certificates."
  value = var.hubble_config.enabled ? {
    for name, cert in local.hubble_tls_certificates : name => {
      namespace   = "kube-system"
      common_name = cert.common_name
      dns_names   = [cert.common_name]
      usages      = cert.usages
    }
  } : {}
}

output "telemetry_endpoints" {
  description = "Configured Prometheus scrape endpoints for cilium-agent, cilium-operator, and Hubble. Null when telemetry_config.enabled is false."
  value = var.telemetry_config.enabled ? {
    metrics_path = var.telemetry_config.metrics_path
    agent = {
      port = var.telemetry_config.agent_port
      tls  = false
    }
    operator = {
      port = var.telemetry_config.operator_port
      tls  = false
    }
    hubble = var.hubble_config.enabled ? {
      port = var.telemetry_config.hubble_port
      tls  = var.telemetry_config.hubble_metrics_tls
    } : null
  } : null
}
