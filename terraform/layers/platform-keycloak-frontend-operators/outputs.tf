output "cert_manager_release" {
  description = "Metadata of the cert-manager Helm release installed on Keycloak."
  value       = one(module.helm_chart_cert_manager[*].release)
}

output "external_secrets_release" {
  description = "Metadata of the External Secrets Operator Helm release installed on Keycloak."
  value       = one(module.helm_chart_external_secrets[*].release)
}

output "flux" {
  description = "Flux controller and Harbor OCI coordinates consumed by security-keycloak-oidc on the Talos runtime, null on the VM runtime."
  value = local.is_runtime_talos ? {
    host                = local.harbor_registry_mirror.host
    chart_repository    = local.harbor_registry_mirror.chart_repository
    manifest_repository = local.harbor_flux_oci[local.keycloak_owner_code].services[local.keycloak_service_key]
    version             = var.operator_chart_versions.flux2
    namespace           = module.helm_chart_flux2[0].controller_config.namespace
    enabled_controllers = module.helm_chart_flux2[0].controller_config.enabled_controllers
  } : null
}

output "flux_bootstrap" {
  description = "Flux OCI bootstrap specification reconciled in security-keycloak-oidc after Flux2 CRDs are Established."
  value       = local.flux_bootstrap
}

output "required_crds_ready" {
  description = "Map of operator and Flux CRDs verified as Established before security-keycloak-oidc plans kubernetes_manifest resources."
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
