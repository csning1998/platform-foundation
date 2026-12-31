
output "cluster_nodes" {
  description = "The physical KVM nodes provisioned for this cluster."
  value       = module.linux_generic_domain.provisioned_nodes
}

output "network_bindings" {
  description = "L2 network identity mapping (Sourced from KVM)."
  value = {
    for tier, config in module.linux_generic_domain.infrastructure_config : tier => {
      nat_net_name         = config.network.nat.name_network
      nat_bridge_name      = config.network.nat.name_bridge
      hostonly_net_name    = config.network.hostonly.name_network
      hostonly_bridge_name = config.network.hostonly.name_bridge
    }
  }
}

output "network_parameters" {
  description = "L3 network configurations (Sourced from KVM)."
  value = {
    for tier, config in module.linux_generic_domain.infrastructure_config : tier => {
      network = {
        nat = {
          cidrv4  = "${config.network.nat.ips.address}/${config.network.nat.ips.prefix}"
          gateway = config.network.nat.ips.address
          dhcp    = config.network.nat.ips.dhcp
        }
        hostonly = {
          cidrv4  = "${config.network.hostonly.ips.address}/${config.network.hostonly.ips.prefix}"
          gateway = config.network.hostonly.ips.address
        }
      }
      # Access scope belongs to the logical layer and is not passed to the KVM module.
      network_access_scope = var.network_infrastructure_map[tier].network.hostonly.cidr
    }
  }
}

output "ansible_inventory" {
  description = "The generated Ansible inventory data and file info."
  value = {
    data      = local.ansible_inventory_data
    content   = module.ansible_runner.inventory.content
    file_path = module.ansible_runner.inventory.file_path
  }
}

output "ssh_config" {
  description = "Generated SSH configuration file metadata."
  value = {
    file_path = local.effective_paths_config.ssh_config
  }
}

# Deprecated Expand-Contract alias kept until Wave 4 layers migrate to ssh_config.
output "ssh_config_file_path" {
  description = "Deprecated Expand-Contract alias for ssh_config.file_path."
  value       = local.effective_paths_config.ssh_config
}

output "ansible_extra_vars" {
  description = "Consolidated extra_vars passed to ansible-runner using N-3 shared-value keys."
  sensitive   = true
  value       = local.ansible_extra_vars
}
