output "cert_manager_release" {
  description = "Metadata of the cert-manager Helm release installed on Harbor Upstream."
  value       = module.helm_chart_cert_manager.release
}

output "external_secrets_release" {
  description = "Metadata of the External Secrets Operator Helm release installed on Harbor Upstream."
  value       = module.helm_chart_external_secrets.release
}

output "required_crds_ready" {
  description = "Map of operator CRD names verified as Established before platform-harbor-upstream-addons plans kubernetes_manifest resources."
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
