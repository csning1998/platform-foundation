
output "runtime" {
  description = "Active runtime of Harbor Upstream from the service catalog: baremetal, rke2, or talos."
  value = {
    name              = local.harbor_runtime
    kubernetes_native = local.kubernetes_native
  }
}

output "harbor_upstream_endpoint" {
  description = "Connection and endpoint facts for Harbor Upstream."
  value = {
    fqdn        = module.terraform_layer_context.primary.fqdn
    listen_ip   = local.harbor_listen_ip
    service_vip = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    pki_key     = module.terraform_layer_context.primary.context.pki_key
  }
}

output "generic_cluster" {
  description = "Facts of the Harbor Upstream VM cluster (baremetal or rke2), with null fields on the Talos runtime."
  value = {
    enabled              = !local.is_runtime_talos
    topology_node        = one(module.establish_platform_harbor_upstream_generic_cluster[*].cluster_nodes)
    ansible_inventory    = one(module.establish_platform_harbor_upstream_generic_cluster[*].ansible_inventory)
    ssh_config_file_path = one(module.establish_platform_harbor_upstream_generic_cluster[*].ssh_config.file_path)
    node_exporter_targets = local.is_runtime_talos ? null : {
      ips  = module.terraform_layer_context.primary.network.node_ips
      port = module.terraform_layer_context.network.node_exporter_port
    }
  }
}

output "rke2_cluster" {
  description = "Facts of the Harbor Upstream RKE2 runtime, with null fields when inactive."
  value = {
    enabled       = local.is_runtime_rke2
    kubeconfig_kv = local.is_runtime_rke2 ? "${local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].cluster_config}/infrastructure/kubeconfig/${module.terraform_layer_context.primary.identity.cluster_name}" : null
    node_ips      = local.is_runtime_rke2 ? local.harbor_node_ips : null
  }
}

output "talos_cluster" {
  description = "Facts of the Harbor Upstream Talos runtime, with null fields when inactive."
  value = {
    enabled       = local.is_runtime_talos
    kubeconfig_kv = local.is_runtime_talos ? local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].cluster_config : null
    node_ips      = local.is_runtime_talos ? local.harbor_node_ips : null
  }
}
