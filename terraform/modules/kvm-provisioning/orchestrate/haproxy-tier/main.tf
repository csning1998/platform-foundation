locals {
  fronted_segments = {
    for key, seg in var.segment_config.infrastructure_map : key => seg
    if key != var.segment_config.excluded_cluster_name
    && !contains(var.runtime_config.kubernetes_native_runtimes, seg.runtime)
    && seg.service_vip_config.vip != null
    && length(seg.backend_servers) > 0
  }

  sorted_node_keys = sort(var.node_config.node_keys)

  extra_networks_by_node = {
    for idx, node_key in local.sorted_node_keys : node_key => {
      for seg_key, seg in local.fronted_segments :
      seg.network.hostonly.name => "${cidrhost(seg.network.hostonly.cidr, var.segment_config.extra_ip_offset + idx)}/${seg.network.hostonly.prefix}"
    }
  }

  service_segments = [
    for seg_key in sort(keys(local.fronted_segments)) : {
      name            = seg_key
      vip             = local.fronted_segments[seg_key].service_vip_config.vip
      cidr            = local.fronted_segments[seg_key].network.hostonly.cidr
      gateway         = local.fronted_segments[seg_key].network.hostonly.gateway
      interface_alias = module.interface_alias[seg_key].alias
      vrid            = tonumber(split(".", local.fronted_segments[seg_key].network.hostonly.cidr)[2])
      ports           = local.fronted_segments[seg_key].service_vip_config.ports
      backend_servers = local.fronted_segments[seg_key].backend_servers
    }
  ]

  fronted_segment_vrids = [for seg in local.service_segments : seg.vrid]

  extra_network_offset_conflicts = flatten([
    for seg_key, seg in local.fronted_segments : [
      for idx in range(length(local.sorted_node_keys)) :
      seg_key
      if contains(
        concat([for server in seg.backend_servers : server.ip], [seg.service_vip_config.vip]),
        cidrhost(seg.network.hostonly.cidr, var.segment_config.extra_ip_offset + idx)
      )
    ]
  ])

  ansible_config = {
    template_vars = {
      utils_asymmetric_routing_mss = var.haproxy_config.global_mss
      access_scope                 = var.haproxy_config.access_scope
    }
    extra_vars = {
      platform_haproxy_service_segments     = jsonencode(local.service_segments)
      platform_haproxy_stats_port           = var.haproxy_config.stats_port
      platform_haproxy_listen_ip            = var.haproxy_config.listen_ip
      platform_haproxy_cluster_name         = var.haproxy_config.cluster_name
      platform_haproxy_owner_code           = var.haproxy_config.owner_code
      platform_haproxy_credential_kv_path   = var.haproxy_config.credential_kv_path
      platform_haproxy_ca_bundle_b64        = var.haproxy_config.ca_bundle_b64
      platform_haproxy_pki_mount            = var.haproxy_config.pki_mount
      platform_haproxy_pki_role             = var.haproxy_config.pki_role
      platform_haproxy_common_name          = var.haproxy_config.common_name
      platform_haproxy_alt_names            = var.haproxy_config.alt_names
      platform_haproxy_ip_sans              = var.haproxy_config.ip_sans
      platform_haproxy_metrics_source_cidrs = jsonencode(var.haproxy_config.metrics_source_cidrs)
    }
  }
}

module "interface_alias" {
  source   = "../../helpers/interface-alias"
  for_each = local.fronted_segments

  name = each.key
}

check "haproxy_vrid_valid" {
  assert {
    condition     = alltrue([for v in local.fronted_segment_vrids : v >= 1 && v <= 255])
    error_message = "Every fronted segment's derived VRID must fall within the valid VRRP range [1, 255]."
  }
  assert {
    condition     = length(local.fronted_segment_vrids) == length(distinct(local.fronted_segment_vrids))
    error_message = "Two fronted segments derived the same VRID; VRRP requires a unique virtual_router_id per L2 segment."
  }
}

check "haproxy_extra_network_offsets_safe" {
  assert {
    condition     = length(local.extra_network_offset_conflicts) == 0
    error_message = "extra_ip_offset collides with a fronted segment's reserved node IPs or VIP for: ${join(", ", local.extra_network_offset_conflicts)}."
  }
}
