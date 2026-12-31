
# metadata preserves the legacy global_* output structure consumed by network and volume calculations.
locals {
  metadata = {
    global_domain_suffix     = var.domain_suffix
    global_network_baseline  = var.network_baseline
    global_topology_network  = module.service_catalog.topology_network
    global_topology_identity = module.service_catalog.topology_identity
    global_volume_map        = module.service_catalog.volume_map
    global_pki_map           = module.service_catalog.pki_map
    global_dns_records       = module.service_catalog.dns_records
    global_credential_paths  = module.service_catalog.credential_paths
  }
}

# Network Map Reference: Zip Network Attributes with Identity Naming SSoT
locals {
  # segments keys merged identity and network attributes by identity.cluster_name for downstream lookup.
  segments = merge([
    for s_name, components in local.metadata.global_topology_identity : {
      for c_name, identity in components : identity.cluster_name => {
        identity        = identity
        network         = local.metadata.global_topology_network[s_name][c_name]
        ssh             = var.service_catalog[s_name].components[c_name].ssh
        credential_path = "${var.service_catalog[s_name].project_code}/${s_name}/${c_name}"
      }
    }
  ]...)
}

# Full Infrastructure Map (All Segments: Consumed by libvirt_network resources)
locals {
  network_infrastructure = {
    for key, data in local.segments : key => {
      hostonly = {
        name        = data.identity.cluster_name
        bridge_name = data.identity.bridge_name_host
        gateway     = cidrhost(data.network.cidr_block, 1)
        cidr        = data.network.cidr_block
        prefix      = 24
        mtu         = local.metadata.global_network_baseline.global_mtu
      }
      nat = {
        name        = "${data.identity.cluster_name}-nat"
        bridge_name = data.identity.bridge_name_nat
        gateway     = data.network.nat_gateway
        cidr        = data.network.nat_cidr_block
        prefix      = 24
        dhcp        = data.network.nat_dhcp
        mtu         = local.metadata.global_network_baseline.global_mtu
        stage       = data.identity.stage
      }
    }
  }
}

# Service Segments with at least one exposed port, used for Identity outputs.
locals {
  network_sorted_segment_keys = sort([
    for k, v in local.segments : k
    if length(v.network.ports) > 0
  ])

  network_service_segments = {
    for key in local.network_sorted_segment_keys : key => {
      name        = key
      bridge_name = local.segments[key].identity.bridge_name_host
      cidr        = local.segments[key].network.cidr_block
      nat_cidr    = local.segments[key].network.nat_cidr_block
      nat_gateway = local.segments[key].network.nat_gateway
      vip         = local.segments[key].network.vip
      ip_range    = local.segments[key].network.ip_range
      ports       = local.segments[key].network.ports
      tags        = local.segments[key].network.tags
      runtime     = local.segments[key].network.runtime
      mtu         = local.metadata.global_network_baseline.global_mtu
      mss         = local.metadata.global_network_baseline.global_mss

      # Use node_ips derived from foundation-metadata directly to avoid re-calculation
      backend_servers = [
        for idx, ip in local.segments[key].network.node_ips : {
          name = "${local.segments[key].identity.node_name_prefix}-${local.segments[key].network.ip_range.start_ip + idx}"
          ip   = ip
        }
      ]
    }
  }
}

# This block omits known_hosts because SSH key scanning requires booted guest connectivity.
locals {
  ssh_hosts = {
    for key, data in local.segments : key => {
      enabled = data.ssh.enabled
      # Each alias matches the zero-padded sequential suffix assigned to the guest hostname.
      nodes = [
        for idx, ip in data.network.node_ips : {
          alias    = "${data.identity.node_name_prefix}-${format("%02d", idx)}"
          hostname = ip
          user     = data.ssh.username
        }
      ]
      identity_algorithm       = data.ssh.identity_algorithm
      strict_host_key_checking = data.ssh.strict_host_key_checking
      password_authentication  = data.ssh.password_authentication
    }
  }

  # ssh_credential_paths filters credential paths to segments with SSH enabled.
  ssh_credential_paths = { for key, data in local.segments : key => data.credential_path if data.ssh.enabled }
}

# Global Infrastructure DNS SSoT (Requires Libvirt Provider >= 0.9.7)
locals {
  global_dns_hosts = [
    for ip in sort(distinct([for r in local.metadata.global_dns_records : r.ip])) : {
      ip = ip
      hostnames = [
        for h in sort(distinct([for r in local.metadata.global_dns_records : r.hostname if r.ip == ip])) : {
          hostname = h
        }
      ]
    }
  ]
}

# Volume Map Reference: Storage Pool and Data Disk realization from foundation-metadata SSoT.
locals {
  global_identity_map = merge([
    for s_name, components in local.metadata.global_topology_identity : {
      for c_name, identity in components : identity.cluster_name => identity
    }
  ]...)

  global_volume_map = local.metadata.global_volume_map

  # unique_pools aggregates root disk and data volume storage pools to guarantee complete host pool provisioning.
  unique_pools = toset(distinct(concat(
    [for key, identity in local.global_identity_map : identity.storage_pool_name],
    [for vol_key, vol_data in local.global_volume_map : vol_data.pool_name]
  )))
}

# This check restricts storage pool names to prevent path traversal outside /var/lib/libvirt/pools/.
check "storage_pool_names_safe" {
  assert {
    condition     = alltrue([for name in local.unique_pools : can(regex("^[a-zA-Z0-9_-]+$", name))])
    error_message = "Storage pool names must contain only alphanumeric characters, hyphens, and underscores."
  }
}
