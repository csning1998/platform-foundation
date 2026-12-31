output "cert_manager_release" {
  description = "Metadata of the cert-manager Helm release installed on Cilium Hubble."
  value       = module.helm_chart_cert_manager.release
}

output "external_secrets_release" {
  description = "Metadata of the External Secrets Operator Helm release installed on Cilium Hubble."
  value       = module.helm_chart_external_secrets.release
}

output "flux" {
  description = "Flux controller and Harbor OCI coordinates consumed by provision-cilium-hubble."
  value = {
    host                = local.harbor_registry_mirror.host
    chart_repository    = local.harbor_registry_mirror.chart_repository
    manifest_repository = local.harbor_flux_oci[local.cilium_hubble_owner_code].services[local.cilium_hubble_service_key]
    version             = var.operator_chart_versions.flux2
    namespace           = module.helm_chart_flux2.controller_config.namespace
    enabled_controllers = module.helm_chart_flux2.controller_config.enabled_controllers
  }
}

output "flux_bootstrap" {
  description = "Flux OCI bootstrap specification reconciled in provision-cilium-hubble after Flux2 CRDs are Established."
  value       = local.flux_bootstrap
}

output "required_crds_ready" {
  description = "Map of Cilium, Gateway API, operator, and Flux CRDs verified as Established before provision-cilium-hubble plans kubernetes_manifest resources."
  value = {
    for name, crd in data.kubernetes_resource.required_crds : name => true
  }
}

output "external_secrets_webhooks_ready" {
  description = "Map of External Secrets ValidatingWebhookConfiguration names verified to carry a non-empty caBundle."
  value = {
    for name, webhook in data.kubernetes_resource.external_secrets_webhooks : name => true
  }
}
