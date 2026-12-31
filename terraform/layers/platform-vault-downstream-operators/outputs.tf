output "runtime" {
  description = "Runtime of the component in the service catalog, passed through from platform-vault-downstream-frontend."
  value       = local.vault_downstream_runtime
}

output "cert_manager_release" {
  description = "Metadata of the cert-manager Helm release installed on Downstream Vault, null on the VM runtime."
  value       = one(module.helm_chart_cert_manager[*].release)
}

output "required_crds_ready" {
  description = "Map of operator CRD names verified as Established before provision-vault-downstream-frontend plans kubernetes_manifest resources."
  value = {
    for name in sort(keys(data.kubernetes_resource.required_crds)) : name => true
  }
}
