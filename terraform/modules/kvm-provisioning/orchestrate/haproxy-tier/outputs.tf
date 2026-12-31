output "runtime" {
  description = "Runtime classification for the HAProxy tier."
  value = {
    name              = var.runtime_config.runtime
    kubernetes_native = contains(var.runtime_config.kubernetes_native_runtimes, var.runtime_config.runtime)
  }
}

output "topology" {
  description = "Fronted segment descriptors, deterministic extra_networks mapping, and offset collision keys."
  value = {
    fronted_segments               = sort(keys(local.fronted_segments))
    service_segments               = local.service_segments
    extra_networks_by_node         = local.extra_networks_by_node
    extra_network_offset_conflicts = local.extra_network_offset_conflicts
  }
}

output "ansible_config" {
  description = "Template and extra vars matching platform_haproxy argument specs."
  value       = local.ansible_config
}
