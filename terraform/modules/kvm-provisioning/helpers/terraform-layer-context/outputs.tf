
output "primary" {
  description = "Primary cluster identity, network, PKI role, FQDN, storage pool, context, and network infrastructure config."
  value = {
    identity          = local.cluster_identity
    network           = local.cluster_network
    pki_role          = local.cluster_pki_role
    fqdn              = local.cluster_fqdn
    storage_pool_name = local.storage_pool_name
    context           = local.primary_context
    network_config    = local.primary_network_config
  }
}

output "network" {
  description = "Tier-keyed network infrastructure, topology maps, and global baseline parameters."
  value = {
    infrastructure_map      = local.network_infrastructure_map
    tier_topology_map       = local.network_tier_topology_map
    global_mss              = var.global_network_baseline.global_mss
    global_mtu              = var.global_network_baseline.global_mtu
    node_exporter_port      = var.global_network_baseline.node_exporter_port
    global_topology_network = var.global_topology_network
  }
}

output "compute" {
  description = "Assembled cluster topology, node identities, role contexts, and guest SSH username."
  value = {
    topology_cluster     = local.topology_cluster
    node_identities      = local.node_identities
    components_context   = local.components_context
    guest_vm_credentials = local.guest_vm_credentials
  }
}

output "vault_downstream" {
  description = "Downstream Vault HTTPS endpoint and raw VIP address."
  value = {
    url         = local.vault_downstream_url
    service_vip = var.vault_downstream_config.service_vip
  }
}

output "vault_agent" {
  description = "Sensitive partial Vault Agent identity bases for primary and per-role targets."
  sensitive   = true
  value = {
    identity_base      = local.vault_agent_identity_base
    all_identity_bases = local.all_vault_agent_identity_bases
  }
}
