
module "terraform_layer_context" {
  source = "../../modules/kvm-provisioning/helpers/terraform-layer-context"

  global_topology_identity = local.state.foundation_libvirt_resources.foundation_topology.identity
  global_topology_network  = local.state.foundation_libvirt_resources.foundation_topology.network
  global_pki_map           = local.state.foundation_libvirt_resources.foundation_pki.map
  global_network_baseline  = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline
  infrastructure_map       = local.state.foundation_libvirt_resources.foundation_topology.infrastructure
  target_config            = { clusters = local.target_clusters }
  host_config = {
    guest_usernames    = local.state.foundation_libvirt_resources.foundation_ssh.usernames
    packer_output_root = "${path.root}/../../../packer/output"
  }
  service_config = local.service_config
  image_config   = var.image_config
}

module "haproxy_tier" {
  source = "../../modules/kvm-provisioning/orchestrate/haproxy-tier"

  runtime_config = {
    runtime                    = local.haproxy_runtime
    kubernetes_native_runtimes = local.kubernetes_native_runtimes
  }

  segment_config = {
    excluded_cluster_name = local.haproxy_cluster_name
    extra_ip_offset       = 240
    infrastructure_map    = local.state.foundation_libvirt_resources.foundation_topology.infrastructure
  }

  node_config = {
    node_keys = local.sorted_node_keys
  }

  haproxy_config = {
    cluster_name         = local.haproxy_cluster_name
    owner_code           = local.foundation_owner_code
    credential_kv_path   = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["haproxy"]["frontend"].app
    listen_ip            = local.haproxy_listen_ip
    stats_port           = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.haproxy_cluster_name].service_vip_config.ports["stats"].frontend_port
    ca_bundle_b64        = base64encode(local.backend_ca_bundle_pem)
    pki_mount            = vault_pki_secret_backend_role.stats.backend
    pki_role             = vault_pki_secret_backend_role.stats.name
    common_name          = local.state.foundation_libvirt_resources.foundation_pki.map[module.terraform_layer_context.primary.context.pki_key].dns_san[0]
    alt_names            = join(",", local.state.foundation_libvirt_resources.foundation_pki.map[module.terraform_layer_context.primary.context.pki_key].dns_san)
    ip_sans              = join(",", module.terraform_layer_context.primary.network.node_ips)
    metrics_source_cidrs = local.observability_scraper_cidrs
    global_mss           = module.terraform_layer_context.network.global_mss
    access_scope         = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.haproxy_cluster_name].network.hostonly.cidr
  }
}

module "establish_platform_haproxy_generic_cluster" {
  source = "../../modules/kvm-provisioning/orchestrate/linux-generic-cluster"
  paths_config = {
    ansible_root = local.state.foundation_libvirt_resources.foundation_paths.ansible_root
    scripts_root = local.state.foundation_libvirt_resources.foundation_paths.scripts_root
    ssh_config   = local.state.foundation_libvirt_resources.foundation_ssh.config_paths[module.terraform_layer_context.primary.identity.cluster_name]
  }

  cluster_identity           = module.terraform_layer_context.primary.identity
  node_identities            = module.terraform_layer_context.compute.node_identities
  topology_cluster           = module.terraform_layer_context.compute.topology_cluster
  network_infrastructure_map = module.terraform_layer_context.network.infrastructure_map
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure

  credentials_system = merge(module.terraform_layer_context.compute.guest_vm_credentials, {
    ssh_private_key_path = local.state.foundation_libvirt_resources.foundation_ssh.identity_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
    ssh_public_key_path  = local.state.foundation_libvirt_resources.foundation_ssh.public_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
  })

  ansible_generic_config = module.haproxy_tier.ansible_config
}
