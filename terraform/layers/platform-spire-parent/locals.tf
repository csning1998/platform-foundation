
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources = data.terraform_remote_state.foundation_libvirt_resources.outputs
  }
}

# This block unwraps JSON registry fields via nonsensitive() because Vault marks all KV values sensitive.
locals {
  registry_bastion = {
    for field, value in nonsensitive(data.vault_generic_secret.registry_bastion.data) : field => jsondecode(value)
  }
  stage_domains = jsondecode(nonsensitive(data.vault_generic_secret.registry_platform_network_allocation.data["stage_domains"]))

  bastion_pki_spire       = local.registry_bastion.pki.constrained_intermediates["pki-intermediate-spire"]
  bastion_pki_platform    = local.registry_bastion.pki.constrained_intermediates["pki-leaf-platform"]
  bastion_pki_workstation = local.registry_bastion.pki.constrained_intermediates["pki-leaf-spire-workstation"]

  bastion_pki_spire_cert_pem     = local.bastion_pki_spire.issuer_certs[local.bastion_pki_spire.root_ca_id]
  bastion_pki_platform_cert_pem  = local.bastion_pki_platform.issuer_certs[local.bastion_pki_platform.root_ca_id]
  bastion_pki_workstation_ca_pem = "${trimspace(local.bastion_pki_workstation.issuer_certs[local.bastion_pki_workstation.root_ca_id])}\n${trimspace(local.registry_bastion.pki.trust_anchors[local.bastion_pki_workstation.root_ca_id])}\n"
}

locals {
  foundation_owner_code = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code

  # This regex fails at plan time if cluster_fqdn deviates from <service>.<stage>.<domain_suffix>.
  spiffe_trust_domain      = regex("^[^.]+\\.(${module.terraform_layer_context.primary.identity.stage}\\..+)$", module.terraform_layer_context.primary.fqdn)[0]
  spire_parent_server_port = module.terraform_layer_context.primary.network_config.service_vip_config.ports.api.frontend_port
  spire_oidc_port          = module.terraform_layer_context.primary.network_config.service_vip_config.ports.oidc.frontend_port
  spire_parent_ip          = one(module.terraform_layer_context.primary.network.node_ips)

  oidc_issuer_chain_pem = "${trimspace(local.registry_bastion.pki.trust_anchors[local.bastion_pki_platform.root_ca_id])}\n${trimspace(local.bastion_pki_platform_cert_pem)}\n"

  # k8s:psat node attestation configures trusted ServiceAccount allowlists for downstream SPIRE child clusters.
  spire_child_k8s_psat_clusters = [
    for c_name, identity in local.state.foundation_libvirt_resources.foundation_topology.identity["spire"] : {
      name                       = identity.cluster_name
      service_account_allow_list = ["spire-system:spire-agent-upstream"]
    }
    if contains(local.state.foundation_libvirt_resources.foundation_topology.kubernetes_native_runtimes, local.state.foundation_libvirt_resources.foundation_topology.infrastructure[identity.cluster_name].runtime)
  ]

  ansible_template_config = {
    utils_asymmetric_routing_mss                   = module.terraform_layer_context.network.global_mss
    spire_parent_vip                               = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    spire_parent_cluster_name                      = module.terraform_layer_context.primary.identity.cluster_name
    platform_spire_parent_spire_parent_ip          = local.spire_parent_ip
    platform_spire_parent_spire_trust_domain       = local.spiffe_trust_domain
    platform_spire_parent_spire_parent_server_port = local.spire_parent_server_port
    platform_spire_parent_oidc_discovery_port      = local.spire_oidc_port
    platform_spire_parent_k8s_psat_clusters        = jsonencode(local.spire_child_k8s_psat_clusters)
    platform_spire_parent_owner_code               = local.foundation_owner_code

    platform_spire_parent_oidc_fqdn              = local.spire_parent_ip
    platform_spire_parent_telemetry_source_cidrs = jsonencode(var.observability_config.scraper_cidrs)
  }

  # ansible_extra_config keeps inputs public while Ansible issues secret ID and listener key via Vault Proxy outside state.
  ansible_extra_config = {
    ansible_user = module.terraform_layer_context.compute.guest_vm_credentials.username

    platform_spire_parent_upstream_authority_url         = local.registry_bastion.vault.endpoint
    platform_spire_parent_upstream_authority_pki_mount   = local.bastion_pki_spire.mount_path
    platform_spire_parent_upstream_authority_auth_mount  = local.registry_bastion.vault.approle_auth_mount
    platform_spire_parent_upstream_authority_role_name   = vault_approle_auth_backend_role.spire_parent_upstream_authority.role_name
    platform_spire_parent_upstream_authority_role_id     = vault_approle_auth_backend_role.spire_parent_upstream_authority.role_id
    platform_spire_parent_upstream_authority_ca_cert_b64 = base64encode(local.registry_bastion.vault.listener_ca_cert_pem)
    platform_spire_parent_oidc_pki_mount                 = vault_pki_secret_backend_role.oidc_discovery.backend
    platform_spire_parent_oidc_pki_role_name             = vault_pki_secret_backend_role.oidc_discovery.name
    platform_spire_parent_oidc_common_name               = module.terraform_layer_context.primary.fqdn
    platform_spire_parent_oidc_ip_sans                   = join(",", module.terraform_layer_context.primary.network.node_ips)
    platform_spire_parent_oidc_issuer_chain_b64          = base64encode(local.oidc_issuer_chain_pem)
    platform_spire_parent_x509pop_ca_cert_b64            = base64encode(local.bastion_pki_workstation_ca_pem)
    platform_spire_parent_trust_domain_reinitialization  = var.spire_trust_domain_reinitialization
  }
}

# target_clusters resolves cluster names from foundation topology without project_code in inputs.
locals {
  primary_role_candidates = [for role, cfg in var.service_config : role if cfg.primary]
  primary_role            = length(local.primary_role_candidates) > 0 ? local.primary_role_candidates[0] : one(keys(var.service_config))

  target_clusters = {
    for role, cfg in var.service_config :
    role => local.state.foundation_libvirt_resources.foundation_topology.identity[cfg.catalog.service][cfg.catalog.component].cluster_name
  }

  # bastion_network_nodes reads reserved Bastion publish addresses from foundation state.
  bastion_network_name = local.state.foundation_libvirt_resources.foundation_bastion_network.network_name
  bastion_network_nodes = {
    for idx, key in sort(keys(var.service_config[local.primary_role].nodes)) : key => {
      (local.bastion_network_name) = local.state.foundation_libvirt_resources.foundation_bastion_network.reserved_addresses.components[local.target_clusters[local.primary_role]][idx]
    }
  }
  service_config = {
    for role, cfg in var.service_config : role => merge(cfg, {
      nodes = {
        for node_key, node in cfg.nodes : node_key => merge(node, {
          extra_networks = role == local.primary_role && length(node.extra_networks) == 0 ? local.bastion_network_nodes[node_key] : node.extra_networks
        })
      }
    })
  }
}
