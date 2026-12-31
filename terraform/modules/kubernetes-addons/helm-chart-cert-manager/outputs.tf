
# This output prepends a Namespace document because helm template omits namespace creation.
output "inline_manifests" {
  description = "Rendered manifest for cluster.inlineManifests, keyed by manifest name. Empty when mode is release."
  value = var.helm_config.mode == "template" ? {
    "cert-manager" = "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: ${var.helm_config.namespace}\n---\n${data.helm_template.cert_manager[0].manifest}"
  } : {}
}

output "values" {
  description = "Rendered Helm values YAML shared across inline_manifests and RKE2 HelmChart CRs."
  value       = local.cert_manager_values[0]
}

output "release" {
  description = "Installed Helm release metadata when mode is release, null when mode is template."
  value = var.helm_config.mode == "release" ? {
    name      = helm_release.cert_manager[0].name
    namespace = helm_release.cert_manager[0].namespace
    version   = helm_release.cert_manager[0].version
  } : null
}
