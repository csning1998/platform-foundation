
locals {
  segments_map = merge([
    for s_name, components in var.global_topology_identity : {
      for c_name, identity in components : identity.cluster_name => {
        identity = identity
        network  = var.global_topology_network[s_name][c_name]
        pki_key  = "${s_name}-${c_name}"
        s_name   = s_name
        c_name   = c_name
      }
    }
  ]...)

  components_context = {
    for role, cluster_name in var.target_clusters : role => local.segments_map[cluster_name]
  }

  primary_role_candidates = [for role, cfg in var.service_config : role if try(cfg.primary, false)]
  effective_primary_role = var.primary_role != null ? var.primary_role : (
    length(local.primary_role_candidates) > 0 ? local.primary_role_candidates[0] : one(keys(var.service_config))
  )

  primary_context = local.components_context[local.effective_primary_role]

  cluster_identity = local.primary_context.identity
  cluster_network  = local.primary_context.network
  cluster_pki_role = var.global_pki_map[local.primary_context.pki_key]
  cluster_fqdn     = local.cluster_pki_role.dns_san[0]
}

# Deduplicates tier parameters by taking index [0], which is safe because roles sharing a tier resolve to the same cluster.
locals {
  network_infrastructure_map_grouped = {
    for role, ctx in local.components_context :
    var.service_config[role].network_tier => var.infrastructure_map[ctx.identity.cluster_name]...
  }

  network_infrastructure_map = {
    for k, v in local.network_infrastructure_map_grouped : k => v[0]
  }

  primary_network_config = local.network_infrastructure_map[var.service_config[local.effective_primary_role].network_tier]

  # Full global_topology_network entry per network_tier, exposing ports (frontend and backend)
  # and node_ips for downstream layers that need non-LB topology data such as metrics endpoints.
  # The ...[0] grouping mirrors network_infrastructure_map. duplicate tiers always resolve to the same cluster.
  network_tier_topology_map_grouped = {
    for role, ctx in local.components_context :
    var.service_config[role].network_tier => ctx.network...
  }

  network_tier_topology_map = {
    for k, v in local.network_tier_topology_map_grouped : k => v[0]
  }
}

locals {
  vault_downstream_url = var.vault_downstream_service_vip != null ? "https://${var.vault_downstream_service_vip}:443" : null

  # A cluster without SSH, such as a Talos cluster, lacks a guest username.
  guest_vm_credentials = {
    username = lookup(var.guest_usernames, local.cluster_identity.cluster_name, null)
  }
}

locals {
  storage_pool_name = local.cluster_identity.storage_pool_name

  resolved_image_path = var.image_config == null ? null : coalesce(
    var.image_config.path_override,
    format(
      "%s/services/%s-%s/%s%s.qcow2",
      var.packer_output_root,
      var.image_config.distro,
      var.image_config.version,
      var.image_config.service,
      var.image_config.service_version != null ? "-${var.image_config.service_version}" : ""
    )
  )

  resolved_service_config = {
    for role_key, cfg in var.service_config : role_key => {
      role            = coalesce(cfg.role, role_key)
      network_tier    = cfg.network_tier
      base_image_path = coalesce(cfg.base_image_path, local.resolved_image_path)
      nodes           = cfg.nodes
    }
  }

  topology_cluster = {
    components        = local.resolved_service_config
    storage_pool_name = local.storage_pool_name
  }

  node_identities = {
    for role, ctx in local.components_context : role => ctx.identity
  }
}

# Constructs partial Vault Agent identity maps augmented downstream with tenant JWT credentials.
locals {
  all_vault_agent_identity_bases = var.vault_downstream_pki_outputs != null ? {
    for role, ctx in local.components_context : role => {
      vault_endpoint = local.vault_downstream_url
      role_name      = var.vault_downstream_pki_outputs.vault_downstream_pki_configuration.leaf_roles[var.global_pki_map[ctx.pki_key].key].name
      ca_cert_b64    = var.vault_downstream_pki_outputs.vault_bastion_pki_trust_anchors.content_b64
      issuer_ca_b64  = var.vault_downstream_pki_outputs.vault_downstream_pki_issuer_cert_b64
      common_name    = var.global_pki_map[ctx.pki_key].dns_san[0]
      pki_mount_path = var.vault_downstream_pki_outputs.vault_downstream_pki_configuration.path
    }
  } : {}

  vault_agent_identity_base = lookup(local.all_vault_agent_identity_bases, local.effective_primary_role, null)
}
