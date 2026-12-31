
module "talos_interface_planner" {
  source = "../../helpers/talos-interface-planner"

  node_config = local.cluster_nodes
  planner_config = {
    storage_pool_name     = var.cluster_identity.storage_pool_name
    service_segment_names = [for seg in local.network_service_segments : seg.name]
  }
  cluster_network     = local.network_primary
  network_infra       = local.network_infrastructure
  cluster_network_map = var.cluster_network_map
}

module "linux_talos_domain" {
  source = "../../configure/linux-talos-domain"

  domain_config = {
    create_networks = false
    talos_iso_path  = local.effective_bootstrap_config.iso_path
    os_disk_format  = var.talos_config.os_disk_format
  }
  talos_cluster_vm_config        = local.cluster_vm_config
  network_infrastructure         = var.network_infrastructure_map
  talos_cluster_service_segments = local.network_service_segments
}

resource "talos_machine_secrets" "this" {
  talos_version = var.talos_config.talos_version
}

# This apply runs bootstrap and secondary control-plane nodes sequentially to prevent concurrent etcd learners.
resource "talos_machine_configuration_apply" "bootstrap" {
  for_each = toset([local.cluster_bootstrap_key])

  # Talos v1.15 removed REBOOT apply mode; auto triggers reboot only when required.
  apply_mode = "auto"

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this[each.key].machine_configuration
  node                        = module.linux_talos_domain.bootstrap_maintenance_address[each.key]
  endpoint                    = module.linux_talos_domain.bootstrap_maintenance_address[each.key]
}

resource "talos_machine_bootstrap" "this" {
  depends_on = [talos_machine_configuration_apply.bootstrap]

  node                 = local.network_hostonly_addresses[local.cluster_bootstrap_key]
  client_configuration = talos_machine_secrets.this.client_configuration

  timeouts = {
    create = var.talos_config.bootstrap_timeout
  }
}

resource "talos_machine_configuration_apply" "secondary_0" {
  depends_on = [talos_machine_bootstrap.this]
  for_each   = toset(slice(local.cluster_secondary_keys, 0, min(1, length(local.cluster_secondary_keys))))

  apply_mode = "auto"

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this[each.key].machine_configuration
  node                        = module.linux_talos_domain.secondary_zero_maintenance_address[each.key]
  endpoint                    = module.linux_talos_domain.secondary_zero_maintenance_address[each.key]

  on_destroy = {
    reset    = true
    graceful = true
    reboot   = false
  }
}

resource "talos_machine_configuration_apply" "secondary_rest" {
  depends_on = [talos_machine_configuration_apply.secondary_0]
  for_each   = toset(length(local.cluster_secondary_keys) > 1 ? slice(local.cluster_secondary_keys, 1, length(local.cluster_secondary_keys)) : [])

  apply_mode = "auto"

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this[each.key].machine_configuration
  node                        = module.linux_talos_domain.maintenance_addresses[each.key]
  endpoint                    = module.linux_talos_domain.maintenance_addresses[each.key]

  on_destroy = {
    reset    = true
    graceful = true
    reboot   = false
  }
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on = [data.talos_cluster_health.this]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.network_hostonly_addresses[local.cluster_bootstrap_key]
}
