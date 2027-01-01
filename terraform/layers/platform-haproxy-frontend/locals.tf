locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources = data.terraform_remote_state.foundation_libvirt_resources.outputs
  }
}

locals {
  foundation_owner_code = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
  haproxy_cluster_name  = local.state.foundation_libvirt_resources.foundation_topology.identity["haproxy"]["frontend"].cluster_name
  haproxy_runtime       = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.haproxy_cluster_name].runtime
}

# This block depends on Bastion Vault alone to avoid a cycle when Downstream Vault uses a VM runtime behind HAProxy.
locals {
  registry_bastion = {
    for field, value in nonsensitive(data.vault_generic_secret.registry_bastion.data) : field => jsondecode(value)
  }
  bastion_pki_platform   = local.registry_bastion.pki.constrained_intermediates["pki-leaf-platform"]
  bastion_pki_downstream = local.registry_bastion.pki.constrained_intermediates["pki-intermediate-vault-downstream"]

  bastion_pki_platform_cert_pem   = local.bastion_pki_platform.issuer_certs[local.bastion_pki_platform.root_ca_id]
  bastion_pki_downstream_cert_pem = local.bastion_pki_downstream.issuer_certs[local.bastion_pki_downstream.root_ca_id]

  # The backends present certificates of pki-leaf-platform or of the Downstream issuer below pki-intermediate-vault-downstream.
  backend_ca_bundle_pem = join("\n", concat(
    [
      for root_id in distinct([
        local.bastion_pki_platform.root_ca_id,
        local.bastion_pki_downstream.root_ca_id,
      ]) : trimspace(local.registry_bastion.pki.trust_anchors[root_id])
    ],
    [
      trimspace(local.bastion_pki_platform_cert_pem),
      trimspace(local.bastion_pki_downstream_cert_pem),
      "",
    ]
  ))
}

locals {
  kubernetes_native_runtimes = local.state.foundation_libvirt_resources.foundation_topology.kubernetes_native_runtimes

  primary_role_candidates = [for role, cfg in var.service_config : role if cfg.primary]
  primary_role            = length(local.primary_role_candidates) > 0 ? local.primary_role_candidates[0] : one(keys(var.service_config))

  sorted_node_keys = sort(keys(var.service_config[local.primary_role].nodes))

  # haproxy_tier owns fronted segment selection, extra NIC addressing, and VRID checks.
  fronted_segments = {
    for key in module.haproxy_tier.topology.fronted_segments :
    key => local.state.foundation_libvirt_resources.foundation_topology.infrastructure[key]
  }

  service_config = {
    for role, cfg in var.service_config : role => merge(cfg, {
      nodes = {
        for node_key, node in cfg.nodes : node_key => merge(node, {
          extra_networks = role == local.primary_role ? module.haproxy_tier.topology.extra_networks_by_node[node_key] : {}
        })
      }
    })
  }

  # haproxy_node_ips derives guest hostonly IPs for the stats listener in place of the operator SSH alias.
  haproxy_node_ips = [
    for node_key, node in var.service_config[local.primary_role].nodes :
    cidrhost(local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.haproxy_cluster_name].network.hostonly.cidr, node.ip_suffix)
  ]
  haproxy_listen_ip = sort(local.haproxy_node_ips)[0]

  # observability_scraper_cidrs defaults to the primary platform-observability quota segment from foundation state.
  observability_scraper_cidrs = length(var.observability_config.scraper_cidrs) > 0 ? var.observability_config.scraper_cidrs : [
    local.state.foundation_libvirt_resources.foundation_external_owners.quotas["platform-observability"].cidr_blocks[0]
  ]

  haproxy_pki_role_name = module.terraform_layer_context.primary.identity.cluster_name
}

# target_clusters resolves cluster names from foundation topology to omit the project code from layer inputs.
locals {
  target_clusters = {
    for role, cfg in var.service_config :
    role => local.state.foundation_libvirt_resources.foundation_topology.identity[cfg.catalog.service][cfg.catalog.component].cluster_name
  }
}
