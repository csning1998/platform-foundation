
module "linux_generic_domain" {
  source = "../../configure/linux-generic-domain"

  guest_config = local.guest_config

  domain_config = {
    create_networks = false
  }
  credentials            = local.guest_hypervisor_credentials
  libvirt_infrastructure = local.hypervisor_kvm_infrastructure
  static_routes          = var.static_routes
}

# This file writes pre-boot host keys into known_hosts before guest networking initializes.
resource "local_file" "known_hosts" {
  filename             = pathexpand("~/.ssh/known_hosts_${var.cluster_identity.cluster_name}")
  file_permission      = "0644"
  directory_permission = "0700"
  content = join("", [
    for k, v in local.flat_node_map :
    "${v.ip} ${module.linux_generic_domain.guest_host_public_keys[k]}\n"
  ])
}

resource "terraform_data" "guest_image_trigger" {
  input = {
    for k, v in local.flat_node_map :
    k => "${basename(dirname(v.base_image_path))}-${basename(v.base_image_path)}"
  }
}

# This resource waits for SSH handshakes between domain creation and guest OS readiness.
resource "sshclient_reachability" "guest_ready" {
  depends_on = [module.linux_generic_domain, local_file.known_hosts]

  config_name = var.cluster_identity.cluster_name
  hosts       = [for k, v in local.flat_node_map : v.ip]

  lifecycle {
    replace_triggered_by = [terraform_data.guest_image_trigger]
  }
}

module "ansible_runner" {
  source     = "../../configure/ansible-runner"
  depends_on = [sshclient_reachability.guest_ready]
  status_trigger = {
    (var.cluster_identity.cluster_name) = local_file.known_hosts.id
    base_images = sha256(jsonencode({
      for k, v in local.flat_node_map :
      k => "${basename(dirname(v.base_image_path))}-${basename(v.base_image_path)}"
    }))
  }

  inventory_data = local.ansible_inventory_data

  ansible_config = {
    # Left unset for OpenSSH to honor per-cluster Host blocks instead of pinning the first -o option.
    known_hosts_path  = null
    identity_key_path = null
    root_path         = local.ansible.root_path
    inventory_file    = local.ansible.inventory_file
    playbook_paths    = local.ansible_playbook_paths
  }

  extra_vars = local.ansible_extra_vars
}
