
# Prepends the target Namespace with Pod Security Admission labels because helm template omits namespace creation.
output "inline_manifests" {
  description = "Rendered manifest for cluster.inlineManifests, keyed by manifest name. Empty when mode is release."
  value = var.helm_config.mode == "template" ? {
    "flux2" = "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: ${var.helm_config.namespace}\n  labels:\n    pod-security.kubernetes.io/enforce: restricted\n    pod-security.kubernetes.io/audit: restricted\n    pod-security.kubernetes.io/warn: restricted\n---\n${local.flux2_rendered_manifest}"
  } : {}
}

output "values" {
  description = "Rendered Helm values YAML shared across inline_manifests and RKE2 HelmChart CRs."
  value       = local.flux2_values[0]
}

output "release" {
  description = "Installed Helm release metadata when mode is release, null when mode is template."
  value = var.helm_config.mode == "release" ? {
    name      = helm_release.flux2[0].name
    namespace = helm_release.flux2[0].namespace
    version   = helm_release.flux2[0].version
  } : null
}

output "controller_config" {
  description = "Structured controller readiness metadata naming the Flux namespace and enabled controller Deployment names."
  value = {
    namespace           = var.helm_config.namespace
    enabled_controllers = local.flux2_controller_deployments
  }
}
