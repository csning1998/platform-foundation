
# Declarations which both runtimes share. runtime-vm.tf and runtime-talos.tf contain the declarations of one runtime each.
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
  service_config = var.service_config
}
