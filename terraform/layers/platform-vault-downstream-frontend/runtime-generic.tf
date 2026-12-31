
# VM runtime path where Ansible handles listener cert issuance and Shamir init via Vault Proxy.
locals {
  vm_ansible_template_config = {
    utils_asymmetric_routing_mss = module.terraform_layer_context.network.global_mss
    platform_vault_vip           = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    platform_vault_cluster_name  = local.vault_downstream_cluster_name
    platform_vault_owner_code    = local.foundation_owner_code
  }

  # Shared by platform_vault unseal tasks and exported for post-reboot CLI unseal.
  vm_ansible_unseal_vars = {
    platform_vault_init_kv_path     = local.foundation_kv_paths.init
    platform_vault_issuer_chain_b64 = base64encode(local.listener_issuer_chain_pem)
    platform_vault_tls_server_name  = module.terraform_layer_context.primary.fqdn
  }

  vm_ansible_extra_config = merge(local.vm_ansible_unseal_vars, {
    ansible_user                 = module.terraform_layer_context.compute.guest_vm_credentials.username
    platform_vault_common_name   = module.terraform_layer_context.primary.fqdn
    platform_vault_pki_mount     = local.bastion_pki_platform.mount_path
    platform_vault_pki_role_name = one(vault_pki_secret_backend_role.vm_listener[*].name)
    platform_vault_alt_names     = join(",", local.vault_listener_dns_names)
  })
}

# Tenant-scoped role issuing IP SANs for node addresses and VIP used in mutual Raft TLS.
resource "vault_pki_secret_backend_role" "vm_listener" {
  count    = local.is_runtime_talos ? 0 : 1
  provider = vault.bastion
  backend  = local.bastion_pki_platform.mount_path
  name     = local.vault_downstream_cluster_name

  allowed_domains    = local.vault_listener_dns_names
  allow_bare_domains = true
  allow_subdomains   = false
  allow_glob_domains = false
  allow_ip_sans      = true
  enforce_hostnames  = true
  require_cn         = true
  allow_any_name     = false

  key_type    = "ec"
  key_bits    = 256
  key_usage   = ["DigitalSignature"]
  server_flag = true
  client_flag = true

  max_ttl = 60 * 60 * 24 * 90 # 90 Days
  ttl     = 60 * 60 * 24 * 90 # 90 Days

  ou = local.state.foundation_libvirt_resources.foundation_pki.map[module.terraform_layer_context.primary.context.pki_key].ou
}

resource "local_file" "unseal_vars" {
  count = local.is_runtime_talos ? 0 : 1

  content              = jsonencode(local.vm_ansible_unseal_vars)
  filename             = abspath("${path.root}/../../../ansible/inventory-${local.vault_downstream_cluster_name}-unseal-vars.json")
  file_permission      = "0644"
  directory_permission = "0755"
}

module "establish_platform_vault_generic_cluster" {
  count  = local.is_runtime_talos ? 0 : 1
  source = "../../modules/kvm-provisioning/orchestrate/linux-generic-cluster"
  paths_config = {
    ansible_root = local.state.foundation_libvirt_resources.foundation_paths.ansible_root
    scripts_root = local.state.foundation_libvirt_resources.foundation_paths.scripts_root
    ssh_config   = local.state.foundation_libvirt_resources.foundation_ssh.config_paths[local.vault_downstream_cluster_name]
  }

  cluster_identity           = module.terraform_layer_context.primary.identity
  node_identities            = module.terraform_layer_context.compute.node_identities
  topology_cluster           = module.terraform_layer_context.compute.topology_cluster
  network_infrastructure_map = module.terraform_layer_context.network.infrastructure_map
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure

  credentials_system = merge(module.terraform_layer_context.compute.guest_vm_credentials, {
    ssh_private_key_path = local.state.foundation_libvirt_resources.foundation_ssh.identity_key_paths[local.vault_downstream_cluster_name]
    ssh_public_key_path  = local.state.foundation_libvirt_resources.foundation_ssh.public_key_paths[local.vault_downstream_cluster_name]
  })

  ansible_generic_config = {
    template_vars = local.vm_ansible_template_config
    extra_vars    = local.vm_ansible_extra_config
  }
}
