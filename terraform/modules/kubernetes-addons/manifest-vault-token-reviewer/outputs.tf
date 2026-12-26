
output "auth_config" {
  description = "Configured auth mount path and ClusterRoleBinding names granting system:auth-delegator to client ServiceAccounts."
  value = {
    auth_path               = vault_kubernetes_auth_backend_config.config.backend
    delegator_binding_names = sort([for binding in kubernetes_cluster_role_binding_v1.delegator : binding.metadata[0].name])
  }
}
