
terraform {
  required_version = ">= 1.14.0"
}

module "deterministic_mac" {
  source = "../deterministic-mac"

  seeds = merge(
    merge([
      for node_name, node_spec in var.node_config : {
        for seg_name in local.planner_config.service_segment_names :
        "${node_name}/service/${seg_name}" => "${var.cluster_network.cidr_block}-${node_name}-${seg_name}"
      }
    ]...),
    merge([
      for node_name, node_spec in var.node_config : {
        for net, cidr in node_spec.extra_networks : "${node_name}/${net}" => "${cidr}-${net}"
      }
    ]...),
  )
}
