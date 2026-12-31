
locals {
  domain_config = {
    create_networks = coalesce(var.domain_config.create_networks, var.create_networks, true)
    talos_iso_path  = coalesce(var.domain_config.talos_iso_path, var.talos_iso_path)
    os_disk_format  = coalesce(var.domain_config.os_disk_format, var.os_disk_format, "raw")
  }
  sorted_node_keys         = sort(keys(var.talos_cluster_vm_config.nodes))
  bootstrap_node_keys      = length(local.sorted_node_keys) > 0 ? toset([local.sorted_node_keys[0]]) : toset([])
  secondary_0_node_keys    = length(local.sorted_node_keys) > 1 ? toset([local.sorted_node_keys[1]]) : toset([])
  secondary_rest_node_keys = length(local.sorted_node_keys) > 2 ? toset(slice(local.sorted_node_keys, 2, length(local.sorted_node_keys))) : toset([])
}

# Role-split lease lookups keep sibling scaling from deferring bootstrap maintenance addresses.
data "libvirt_domain_interface_addresses" "bootstrap" {
  for_each = local.bootstrap_node_keys

  domain = libvirt_domain.nodes[each.key].uuid
  source = "lease"

  lifecycle {
    postcondition {
      condition = length([
        for addr in flatten([
          for iface in self.interfaces :
          iface.addrs if lower(iface.hwaddr) == lower(var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac)
        ]) : addr.addr if addr.type == "ipv4"
      ]) == 1
      error_message = "Expected exactly one IPv4 DHCP lease on the NAT interface (MAC ${var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac}) for node '${each.key}'; the maintenance-mode address is not yet stable."
    }
  }
}

data "libvirt_domain_interface_addresses" "secondary_0" {
  for_each = local.secondary_0_node_keys

  domain = libvirt_domain.nodes[each.key].uuid
  source = "lease"

  lifecycle {
    postcondition {
      condition = length([
        for addr in flatten([
          for iface in self.interfaces :
          iface.addrs if lower(iface.hwaddr) == lower(var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac)
        ]) : addr.addr if addr.type == "ipv4"
      ]) == 1
      error_message = "Expected exactly one IPv4 DHCP lease on the NAT interface (MAC ${var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac}) for node '${each.key}'; the maintenance-mode address is not yet stable."
    }
  }
}

data "libvirt_domain_interface_addresses" "nodes" {
  for_each = local.secondary_rest_node_keys

  # Domain interface address queries require domain UUIDs. Numeric domain runtime IDs (`id`) are rejected.
  domain = libvirt_domain.nodes[each.key].uuid
  source = "lease"

  # This postcondition validates lease list boundaries to surface diagnostic node identifiers on failure.
  lifecycle {
    postcondition {
      condition = length([
        for addr in flatten([
          for iface in self.interfaces :
          iface.addrs if lower(iface.hwaddr) == lower(var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac)
        ]) : addr.addr if addr.type == "ipv4"
      ]) == 1
      error_message = "Expected exactly one IPv4 DHCP lease on the NAT interface (MAC ${var.talos_cluster_vm_config.nodes[each.key].interfaces[0].mac}) for node '${each.key}'; the maintenance-mode address is not yet stable."
    }
  }
}
