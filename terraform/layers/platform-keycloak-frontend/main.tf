
# Declarations which both runtimes share. runtime-vm.tf and runtime-talos.tf contain the declarations of one runtime each.
module "terraform_layer_context" {
  source = "../../modules/kvm-provisioning/helpers/terraform-layer-context"

  guest_usernames              = local.state.foundation_libvirt_resources.foundation_ssh.usernames
  global_pki_map               = local.state.security_vault_downstream_tenants.foundation_pki.map
  global_topology_identity     = local.state.foundation_libvirt_resources.foundation_topology.identity
  global_topology_network      = local.state.foundation_libvirt_resources.foundation_topology.network
  global_network_baseline      = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline
  infrastructure_map           = local.state.foundation_libvirt_resources.foundation_topology.infrastructure
  vault_downstream_service_vip = local.state.security_vault_downstream_tenants.vault_downstream_service_vip
  vault_downstream_pki_outputs = {
    vault_downstream_pki_configuration   = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration
    vault_bastion_pki_trust_anchors      = local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors
    vault_downstream_pki_issuer_cert_b64 = local.state.security_vault_downstream_pki.vault_downstream_pki_issuer_cert_b64
  }

  target_clusters    = local.target_clusters
  image_config       = var.image_config
  service_config     = var.service_config
  packer_output_root = "${path.root}/../../../packer/output"
}
