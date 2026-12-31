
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

# Deprecated Expand-Contract aliases kept until Wave 4 layers migrate to credentials and topology.
output "kubeconfig_raw" {
  description = "Deprecated Expand-Contract alias for credentials.kubeconfig_raw."
  sensitive   = true
  value       = talos_cluster_kubeconfig.this.kubeconfig_raw
}

output "client_configuration" {
  description = "Deprecated Expand-Contract alias for credentials.client_configuration."
  sensitive   = true
  value       = talos_machine_secrets.this.client_configuration
}

output "hostonly_addresses" {
  description = "Deprecated Expand-Contract alias for topology.hostonly_addresses."
  value       = local.network_hostonly_addresses
}

output "bootstrap_node_key" {
  description = "Deprecated Expand-Contract alias for topology.bootstrap_node_key."
  value       = local.cluster_bootstrap_key
}

output "volume_mount_path" {
  description = "Deprecated Expand-Contract alias for topology.volume_mount_path."
  value       = var.volume_config == null ? null : "/var/mnt/${var.volume_config.name}"
}
