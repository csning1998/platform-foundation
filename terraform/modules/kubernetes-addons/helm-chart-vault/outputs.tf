
# This output derives DNS names from inputs alone to feed listener certificates before the Helm release exists.
output "listener_names" {
  description = "DNS names which the listener certificate MUST contain: the Service, the active Service, the headless Service, and every raft peer under the cluster domain."
  value = {
    service_domain = local.service_domain
    dns_names = concat(
      [for service in ["", "-active", "-internal"] : "${local.release_name}${service}.${local.service_domain}"],
      local.peer_names,
    )
  }
}

output "vault_servers" {
  description = "Coordinates which the init and unseal play reads: the namespace, the pod names in ordinal order, and the container name."
  value = {
    namespace = var.helm_config.namespace
    pods      = [for ordinal in range(var.raft_config.replicas) : "${local.release_name}-${ordinal}"]
    container = local.release_name
    release   = "${helm_release.vault.name}-${helm_release.vault.metadata.revision}"
    seal      = local.transit_enabled ? "transit" : "shamir"
  }
}

output "raft_storage" {
  description = "Effective Raft storage configuration for deterministic single-node or HA local PV binding."
  value = {
    mode              = local.static_local_enabled ? "static_local" : "dynamic"
    storage_class     = local.effective_storage_class
    local_path        = local.static_local_enabled ? var.vault_config.static_local_path : null
    reclaim_policy    = local.static_local_enabled ? kubernetes_storage_class_v1.raft_local[0].reclaim_policy : null
    node_affinity_key = local.static_local_enabled ? local.static_local_affinity : null
    pv_count          = length(local.static_local_pv_keys)
  }
}
