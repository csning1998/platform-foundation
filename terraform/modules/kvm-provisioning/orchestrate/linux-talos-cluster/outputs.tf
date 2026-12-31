
output "credentials" {
  description = "Sensitive Talos kubeconfig and client credentials retrieved after cluster health checks converge."
  sensitive   = true
  value = {
    kubeconfig_raw       = talos_cluster_kubeconfig.this.kubeconfig_raw
    client_configuration = talos_machine_secrets.this.client_configuration
  }
}

output "topology" {
  description = "Non-sensitive Talos cluster node addresses, bootstrap key, health-check mode, and optional user volume mount path."
  value = {
    hostonly_addresses     = local.network_hostonly_addresses
    bootstrap_node_key     = local.cluster_bootstrap_key
    skip_kubernetes_checks = data.talos_cluster_health.this.skip_kubernetes_checks
    volume_mount_path      = var.volume_config == null ? null : "/var/mnt/${var.volume_config.name}"
  }
}
