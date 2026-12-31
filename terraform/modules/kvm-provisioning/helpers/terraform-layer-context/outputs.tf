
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
    service_vip = local.effective_vault_downstream_service_vip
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

# Transitional Expand-Contract shims; removed after layer callers migrate.
output "cluster_identity" {
  description = "Deprecated flat output superseded by primary.identity."
  value       = local.cluster_identity
}

output "cluster_network" {
  description = "Deprecated flat output superseded by primary.network."
  value       = local.cluster_network
}

output "cluster_pki_role" {
  description = "Deprecated flat output superseded by primary.pki_role."
  value       = local.cluster_pki_role
}

output "cluster_fqdn" {
  description = "Deprecated flat output superseded by primary.fqdn."
  value       = local.cluster_fqdn
}

output "network_infrastructure_map" {
  description = "Deprecated flat output superseded by network.infrastructure_map."
  value       = local.network_infrastructure_map
}

output "primary_network_config" {
  description = "Deprecated flat output superseded by primary.network_config."
  value       = local.primary_network_config
}

output "network_tier_topology_map" {
  description = "Deprecated flat output superseded by network.tier_topology_map."
  value       = local.network_tier_topology_map
}

output "guest_vm_credentials" {
  description = "Deprecated flat output superseded by compute.guest_vm_credentials."
  value       = local.guest_vm_credentials
}

output "vault_downstream_url" {
  description = "Deprecated flat output superseded by vault_downstream.url."
  value       = local.vault_downstream_url
}

output "storage_pool_name" {
  description = "Deprecated flat output superseded by primary.storage_pool_name."
  value       = local.storage_pool_name
}

output "topology_cluster" {
  description = "Deprecated flat output superseded by compute.topology_cluster."
  value       = local.topology_cluster
}

output "node_identities" {
  description = "Deprecated flat output superseded by compute.node_identities."
  value       = local.node_identities
}

output "vault_agent_identity_base" {
  description = "Deprecated flat output superseded by vault_agent.identity_base."
  value       = local.vault_agent_identity_base
  sensitive   = true
}

output "global_mss" {
  description = "Deprecated flat output superseded by network.global_mss."
  value       = var.global_network_baseline.global_mss
}

output "global_mtu" {
  description = "Deprecated flat output superseded by network.global_mtu."
  value       = var.global_network_baseline.global_mtu
}

output "node_exporter_port" {
  description = "Deprecated flat output superseded by network.node_exporter_port."
  value       = var.global_network_baseline.node_exporter_port
}

output "primary_context" {
  description = "Deprecated flat output superseded by primary.context."
  value       = local.primary_context
}

output "components_context" {
  description = "Deprecated flat output superseded by compute.components_context."
  value       = local.components_context
}

output "vault_downstream_service_vip" {
  description = "Deprecated flat output superseded by vault_downstream.service_vip."
  value       = local.effective_vault_downstream_service_vip
}

output "all_vault_agent_identity_bases" {
  description = "Deprecated flat output superseded by vault_agent.all_identity_bases."
  value       = local.all_vault_agent_identity_bases
  sensitive   = true
}

output "global_topology_network" {
  description = "Deprecated flat output superseded by network.global_topology_network."
  value       = var.global_topology_network
}
