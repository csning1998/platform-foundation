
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
  image_config   = var.image_config
  service_config = local.service_config
}

module "establish_platform_spire_parent_generic_cluster" {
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

  # credentials_system combines cluster-specific SSH keypairs from foundation resources with Vault baseline credentials.
  credentials_system = merge(module.terraform_layer_context.compute.guest_vm_credentials, {
    ssh_private_key_path = local.state.foundation_libvirt_resources.foundation_ssh.identity_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
    ssh_public_key_path  = local.state.foundation_libvirt_resources.foundation_ssh.public_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
  })

  ansible_generic_config = {
    template_vars = local.ansible_template_config
    extra_vars    = local.ansible_extra_config
  }
}
