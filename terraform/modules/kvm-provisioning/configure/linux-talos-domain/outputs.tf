
locals {
  all_interface_addresses = merge(
    data.libvirt_domain_interface_addresses.bootstrap,
    data.libvirt_domain_interface_addresses.secondary_0,
    data.libvirt_domain_interface_addresses.nodes,
  )
}

output "hostonly_addresses" {
  description = "Static HostOnly interface IP addresses per node, extracted from interface index 1 following the NAT-first, HostOnly-second convention."
  value = {
    for key, node in var.talos_cluster_vm_config.nodes :
    key => split("/", node.interfaces[1].addresses[0])[0]
  }
}

output "bootstrap_maintenance_address" {
  description = "Bootstrap node NAT IPv4 address during Talos maintenance mode, isolated from sibling scaling."
  value = {
    for key in local.bootstrap_node_keys :
    key => one([
      for addr in flatten([
        for iface in data.libvirt_domain_interface_addresses.bootstrap[key].interfaces :
        iface.addrs if lower(iface.hwaddr) == lower(var.talos_cluster_vm_config.nodes[key].interfaces[0].mac)
      ]) : addr.addr if addr.type == "ipv4"
    ])
  }
}

output "secondary_zero_maintenance_address" {
  description = "First secondary node NAT IPv4 address during Talos maintenance mode, isolated from remaining sibling scaling."
  value = {
    for key in local.secondary_0_node_keys :
    key => one([
      for addr in flatten([
        for iface in data.libvirt_domain_interface_addresses.secondary_0[key].interfaces :
        iface.addrs if lower(iface.hwaddr) == lower(var.talos_cluster_vm_config.nodes[key].interfaces[0].mac)
      ]) : addr.addr if addr.type == "ipv4"
    ])
  }
}

output "maintenance_addresses" {
  description = "Per-node NAT IPv4 address during Talos maintenance mode, resolved from libvirt DHCP leases matched by NAT interface MAC address."
  value = {
    for key, node in var.talos_cluster_vm_config.nodes :
    key => one([
      for addr in flatten([
        for iface in local.all_interface_addresses[key].interfaces :
        iface.addrs if lower(iface.hwaddr) == lower(node.interfaces[0].mac)
      ]) : addr.addr if addr.type == "ipv4"
    ])
  }
}

output "domain_ids" {
  description = "Libvirt domain UUIDs keyed by node name, allowing lifecycle checks on domain replacement."
  value = {
    for key, domain in libvirt_domain.nodes : key => domain.uuid
  }
}
