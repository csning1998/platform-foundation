
# This output prepends a Namespace document because helm template omits namespace creation.
output "inline_manifests" {
  description = "Rendered manifest for cluster.inlineManifests, keyed by manifest name. Empty when mode is release."
  value = var.helm_config.mode == "template" ? {
    "external-secrets" = "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: ${var.helm_config.namespace}\n---\n${data.helm_template.external_secrets[0].manifest}"
  } : {}
}

output "values" {
  description = "Rendered Helm values YAML shared across inline_manifests and RKE2 HelmChart CRs."
  value       = local.external_secrets_values[0]
}

output "release" {
  description = "Installed Helm release metadata when mode is release, null when mode is template."
  value = var.helm_config.mode == "release" ? {
    name      = helm_release.external_secrets[0].name
    namespace = helm_release.external_secrets[0].namespace
    version   = helm_release.external_secrets[0].version
  } : null
}
