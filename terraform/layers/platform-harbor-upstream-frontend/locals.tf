
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources      = data.terraform_remote_state.foundation_libvirt_resources.outputs
    platform_spire_parent             = data.terraform_remote_state.platform_spire_parent.outputs
    security_vault_downstream_pki     = data.terraform_remote_state.security_vault_downstream_pki.outputs
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    provision_spire_child             = data.terraform_remote_state.provision_spire_child.outputs
  }
}

# The operator of this component logs in to the Downstream Vault with the JWT-SVID of the SPIRE Parent.
locals {
  terraform_operator_subject = { service = "harbor-upstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
  tenant_login               = local.state.security_vault_downstream_tenants.vault_downstream_tenants.tenant_login[module.terraform_layer_context.primary.identity.cluster_name]

  vault_agent_identity = {
    vault_endpoint  = module.terraform_layer_context.vault_agent.identity_base.vault_endpoint
    auth_role_name  = local.tenant_login.role_name
    role_name       = module.terraform_layer_context.vault_agent.identity_base.role_name
    ca_cert_b64     = module.terraform_layer_context.vault_agent.identity_base.ca_cert_b64
    issuer_cert_b64 = module.terraform_layer_context.vault_agent.identity_base.issuer_ca_b64
    common_name     = module.terraform_layer_context.vault_agent.identity_base.common_name
    auth_mount      = local.tenant_login.auth_mount
    pki_mount       = module.terraform_layer_context.vault_agent.identity_base.pki_mount_path
  }
}

# Certificate IP SANs include the catalog service VIP to support the HAProxy-fronted VIP.
locals {
  harbor_node_ips = flatten([
    for comp_name, comp_config in var.service_config : [
      for node_suffix, node_data in comp_config.nodes :
      cidrhost(module.terraform_layer_context.primary.network_config.network.hostonly.cidr, node_data.ip_suffix)
    ]
  ])

  # harbor_listen_ip selects the lowest sorted IP to stay deterministic across map iterations.
  harbor_listen_ip = sort(local.harbor_node_ips)[0]

  harbor_runtime       = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.target_clusters["harbor_upstream"]].runtime
  is_runtime_talos     = local.harbor_runtime == "talos"
  is_runtime_rke2      = local.harbor_runtime == "rke2"
  is_runtime_baremetal = !local.is_runtime_talos && !local.is_runtime_rke2
  kubernetes_native    = local.is_runtime_talos || local.is_runtime_rke2

  # utils_vault_agent issues the listener certificate directly on baremetal VMs without state-persisted keys.
  downstream_pki_listener_bundle = null

  bastion_network_nodes = {
    for idx, key in sort(keys(var.service_config["harbor_upstream"].nodes)) : key => {
      (local.state.foundation_libvirt_resources.foundation_bastion_network.network_name) = local.state.foundation_libvirt_resources.foundation_bastion_network.addresses[local.target_clusters["harbor_upstream"]][idx]
    }
  }

  spiffe_workload_id = "spiffe://${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/${module.terraform_layer_context.primary.context.s_name}/${module.terraform_layer_context.primary.context.c_name}"
}

locals {
  ansible_template_vars_rke2 = {
    platform_rke2_cluster_name                 = module.terraform_layer_context.primary.identity.cluster_name
    platform_rke2_api_server_vip               = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    platform_rke2_api_server_port              = contains(keys(module.terraform_layer_context.primary.network.ports), "api-server") ? module.terraform_layer_context.primary.network.ports["api-server"].frontend_port : null
    platform_rke2_pod_cidr                     = module.terraform_layer_context.primary.network.pod_cidr
    platform_rke2_service_cidr                 = module.terraform_layer_context.primary.network.service_cidr
    platform_rke2_cluster_ips                  = local.harbor_node_ips
    platform_rke2_routing_mss                  = module.terraform_layer_context.network.global_mss
    platform_rke2_static_routes                = []
    platform_rke2_registry_host                = ""
    platform_rke2_enable_hubble_firewall       = false
    platform_rke2_enable_etcd_metrics_firewall = true
    platform_rke2_manage_vip                   = true
    platform_rke2_vault_downstream_kv_path     = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].cluster_config
    platform_rke2_node_cidrs                   = [module.terraform_layer_context.primary.network_config.network.hostonly.cidr]
    platform_rke2_client_cidrs = compact([
      lookup(local.state.foundation_libvirt_resources.foundation_network_global.network_baseline, "cidr_block", ""),
      module.terraform_layer_context.primary.network_config.network.hostonly.cidr,
    ])
    platform_rke2_extra_firewall_ports = [
      { port = 30080, proto = "tcp" },
      { port = 30443, proto = "tcp" },
      { port = 9090, proto = "tcp" },
    ]
    platform_rke2_bootstrap_helm_charts = []
  }

  ansible_template_vars_baremetal = {
    utils_asymmetric_routing_mss          = module.terraform_layer_context.network.global_mss
    access_scope                          = module.terraform_layer_context.primary.network_config.network.hostonly.cidr
    service_name                          = module.terraform_layer_context.primary.context.s_name
    service_identifier                    = module.terraform_layer_context.primary.context.s_name
    platform_harbor_upstream_fqdn         = module.terraform_layer_context.primary.fqdn
    platform_harbor_upstream_vip          = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    platform_harbor_upstream_tls_port     = module.terraform_layer_context.primary.network_config.service_vip_config.ports["https"].frontend_port
    platform_harbor_upstream_metrics_port = module.terraform_layer_context.primary.network_config.service_vip_config.ports["metrics"].frontend_port
    platform_harbor_upstream_listen_ip    = local.harbor_listen_ip
    platform_harbor_upstream_cluster_ips  = local.harbor_node_ips
  }

  # jsonencode/jsondecode preserves heterogeneous runtime variable maps without conditional object unification.
  ansible_template_vars = jsondecode(
    local.is_runtime_rke2
    ? jsonencode(local.ansible_template_vars_rke2)
    : (local.is_runtime_baremetal ? jsonencode(local.ansible_template_vars_baremetal) : "{}")
  )

  # Vault access configuration for Ansible operator login and secret retrieval.
  vault_access = {
    downstream = {
      endpoint     = local.state.security_vault_downstream_tenants.vault_downstream_url
      ca_cert_path = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
      auth_mount   = local.terraform_operator.auth_mount
      role         = local.terraform_operator.role_name
      wrapper      = local.terraform_operator.wrapper_name
    }
  }

  ansible_extra_vars = {
    platform_harbor_upstream_credential_kv_path = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].app
    vault_access                                = jsonencode(local.vault_access)

    spire_trust_domain                 = local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain
    spire_workload_spiffe_id           = local.spiffe_workload_id
    spire_cluster_name                 = module.terraform_layer_context.primary.identity.cluster_name
    spire_child_join_token_kv_path     = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["spire"]["child"].join_token
    spire_child_agent_ip               = local.state.provision_spire_child.spire_child_agent_endpoint.address
    spire_child_agent_port             = tostring(local.state.provision_spire_child.spire_child_agent_endpoint.port)
    spire_child_api_server_url         = local.state.provision_spire_child.spire_child_api_server.url
    spire_child_api_server_ca_cert_b64 = local.state.provision_spire_child.spire_child_api_server.ca_cert_b64
    spire_child_jwt_audience           = local.state.provision_spire_child.spire_child_api_server.jwt_audience
    spire_child_jwt_spiffe_id          = "spiffe://${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/terraform-operator/spire/child"
    spire_attestation_mode             = "x509pop"
    spire_x509pop_node_alias_spiffe_id = "spiffe://${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/${module.terraform_layer_context.primary.identity.cluster_name}"
    spire_x509pop_subject_cn           = "${module.terraform_layer_context.primary.identity.cluster_name}.${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}"
    spire_x509pop_pki_mount            = local.state.security_vault_downstream_tenants.spire_node_pki.mount_path
    spire_x509pop_pki_role             = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
    vault_agent_jwt_audience           = local.tenant_login.audience

    # SPIRE Child bootstrap metadata and operator login coordinates reside in Downstream Vault.
    vault_operator_url              = local.state.security_vault_downstream_tenants.vault_downstream_url
    vault_operator_ca_cert_path     = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    vault_operator_client_cert_path = ""
    vault_operator_client_key_path  = ""
    vault_operator_wrapper          = local.terraform_operator.wrapper_name
    vault_operator_spiffe_id        = "spiffe://${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/terraform-operator/${local.terraform_operator_subject.service}/${local.terraform_operator_subject.component}"
    vault_operator_role_name        = local.terraform_operator.role_name
    vault_operator_auth_mount       = local.terraform_operator.auth_mount
  }
}

# Target cluster names derive from the foundation topology to keep inputs free of project codes.
locals {
  target_clusters = {
    for role, cfg in var.service_config :
    role => local.state.foundation_libvirt_resources.foundation_topology.identity[cfg.catalog.service][cfg.catalog.component].cluster_name
  }
}
