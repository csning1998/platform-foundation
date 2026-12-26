output "runtime" {
  description = "Runtime classification for the HAProxy tier."
  value = {
    name              = var.runtime_config.runtime
    kubernetes_native = contains(var.runtime_config.kubernetes_native_runtimes, var.runtime_config.runtime)
  }
}

output "fronted_segments" {
  description = "Fronted non-Kubernetes segment keys."
  value       = sort(keys(local.fronted_segments))
}

output "service_segments" {
  description = "HAProxy and Keepalived segment descriptors derived from fronted_segments."
  value       = local.service_segments
}

output "extra_networks_by_node" {
  description = "Per-node extra_networks attachment map for each fronted segment."
  value       = local.extra_networks_by_node
}

output "extra_network_offset_conflicts" {
  description = "Segment keys where extra_ip_offset collides with a backend or VIP."
  value       = local.extra_network_offset_conflicts
}

output "ansible_config" {
  description = "Template and extra vars matching platform_haproxy argument specs."
  value       = local.ansible_config
}
