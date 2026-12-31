
# These outputs wrap values in objects with null fields because Terraform omits top-level null outputs.
output "runtime" {
  description = "Runtime of the component in the service catalog, passed through from platform-vault-downstream-frontend: the runtime name, and whether the runtime is Kubernetes native."
  value       = local.vault_downstream_runtime
}

output "talos_cluster" {
  description = "Facts of the in-cluster Vault servers on the Talos runtime, with null fields on the VM runtime: whether the runtime applies, server coordinates, and the deterministic cluster instance fingerprint."
  value = {
    enabled             = local.is_runtime_talos
    vault_servers       = one(module.helm_chart_vault[*].vault_servers)
    cluster_instance_id = local.vault_cluster_instance_id
  }
}
