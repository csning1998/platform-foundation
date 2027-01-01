
output "foundation_topology" {
  description = "Topology of every service segment: identity, network, service segments, and the physical realization that bridges identity and service VIPs, all keyed by the SSoT identity."
  value       = module.foundation_libvirt_resources.topology
}

output "foundation_network_global" {
  description = "Global facts shared by every consumer: network baseline, root domain suffix, and the hostname to VIP records."
  value       = module.foundation_libvirt_resources.network_global
}

output "foundation_pki" {
  description = "PKI facts derived from the service catalog: the DNS SANs and organizational context per certificate."
  value       = module.foundation_libvirt_resources.pki
}

output "foundation_storage" {
  description = "Physical realization of the storage layout: the pools and data disks, and the calculated volume attributes."
  value       = module.foundation_libvirt_resources.storage
}

output "foundation_identity" {
  description = "Identity facts for this repository: owner_code, project_code, repository_name, and stage_domains."
  value = {
    owner_code      = var.foundation_identity.owner_code
    project_code    = var.foundation_identity.owner_code
    repository_name = var.foundation_identity.repository_name
    stage_domains   = local.stage_domains
  }
}

output "foundation_external_owners" {
  description = "Network quotas and reserved service names assigned to external owner repositories."
  value = {
    quotas = local.external_owner_quotas
  }
}

output "foundation_clustermesh" {
  description = "ClusterMesh member clusters derived from kubernetes_native_runtimes and the clustermesh-excluded catalog tag."
  value = {
    exclude_tag    = local.clustermesh_exclude_tag
    apiserver_port = local.clustermesh_apiserver_port
    members        = local.clustermesh_members
  }
}

output "foundation_vault_path" {
  description = "Vault KV coordinates of the service catalog: the owner_code segment, the folder of each component, the leaf paths below each component folder, the SSH identity leaf keyed by cluster_name, and the normalized addon and OIDC client paths."
  value = {
    owner_code            = local.foundation_owner_code
    project_code          = local.foundation_owner_code
    credential_paths      = module.foundation_libvirt_resources.vault_path.credential_paths
    kv_paths              = local.foundation_kv_paths
    addon_paths           = local.foundation_addon_paths
    oidc_client_base_path = local.oidc_client_base_path
    oidc_client_paths     = local.foundation_oidc_client_paths
    ssh_credential_paths = {
      for key, base in module.foundation_libvirt_resources.vault_path.ssh_credential_paths : key => "${base}/${local.kv_leaf.ssh}"
    }
  }
}

output "foundation_ssh" {
  description = "Local file paths of the SSH client material written by this layer, keyed by cluster_name. The known_hosts path is shared with the linux-generic-cluster instance of the same cluster_name."
  value = {
    identity_key_paths = module.ssh_identity_bootstrap.identity_key_private_paths
    public_key_paths   = module.ssh_identity_bootstrap.identity_key_public_paths
    config_paths       = module.ssh_identity_bootstrap.host_config_paths
    known_hosts_paths  = module.ssh_identity_bootstrap.known_hosts_paths
    usernames          = { for key, host in module.foundation_libvirt_resources.ssh_identity.hosts : key => host.nodes[0].user if host.enabled && length(host.nodes) > 0 }
  }
}

output "foundation_paths" {
  description = "Absolute paths of the repository directories which the layers hand to modules. The paths resolve on the host which applies this layer, as the paths of foundation_ssh do."
  value = {
    ansible_root  = abspath("${path.root}/../../../ansible")
    scripts_root  = abspath("${path.root}/../../../shell")
    packer_output = abspath("${path.root}/../../../packer/output")
  }
}
