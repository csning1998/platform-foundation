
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
  tenant_login               = local.state.security_vault_downstream_tenants.vault_downstream_tenants.tenant_login[module.terraform_layer_context.cluster_identity.cluster_name]

  vault_agent_identity = {
    vault_endpoint  = module.terraform_layer_context.vault_agent_identity_base.vault_endpoint
    auth_role_name  = local.tenant_login.role_name
    role_name       = module.terraform_layer_context.vault_agent_identity_base.role_name
    ca_cert_b64     = module.terraform_layer_context.vault_agent_identity_base.ca_cert_b64
    issuer_cert_b64 = module.terraform_layer_context.vault_agent_identity_base.issuer_ca_b64
    common_name     = module.terraform_layer_context.vault_agent_identity_base.common_name
    auth_mount      = local.tenant_login.auth_mount
    pki_mount       = module.terraform_layer_context.vault_agent_identity_base.pki_mount_path
  }
}

# Requires inclusion of the catalog service VIP within the certificate IP SAN to support the HAProxy-fronted VIP.
locals {
  harbor_node_ips = flatten([
    for comp_name, comp_config in var.service_config : [
      for node_suffix, node_data in comp_config.nodes :
      cidrhost(module.terraform_layer_context.primary_network_config.network.hostonly.cidr, node_data.ip_suffix)
    ]
  ])

  # Bootstrap listener endpoints MUST bind to the lowest numerical IP address
  # to guarantee deterministic configuration across non-ordered map iterations.
  harbor_listen_ip = sort(local.harbor_node_ips)[0]

  downstream_pki_listener_bundle = {
    server_cert_b64 = base64encode(vault_pki_secret_backend_cert.listener.certificate)
    server_key_b64  = base64encode(vault_pki_secret_backend_cert.listener.private_key)
    ca_cert_b64     = module.terraform_layer_context.vault_agent_identity_base.ca_cert_b64
  }

  spiffe_workload_id = "spiffe://${local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/${module.terraform_layer_context.primary_context.s_name}/${module.terraform_layer_context.primary_context.c_name}"
}

locals {
  ansible_template_vars = {
    utils_asymmetric_routing_mss          = module.terraform_layer_context.global_mss
    access_scope                          = module.terraform_layer_context.primary_network_config.network.hostonly.cidr
    service_name                          = module.terraform_layer_context.primary_context.s_name
    service_identifier                    = module.terraform_layer_context.primary_context.s_name
    platform_harbor_upstream_fqdn         = module.terraform_layer_context.cluster_fqdn
    platform_harbor_upstream_vip          = module.terraform_layer_context.primary_network_config.lb_config.vip
    platform_harbor_upstream_tls_port     = module.terraform_layer_context.primary_network_config.lb_config.ports["https"].frontend_port
    platform_harbor_upstream_metrics_port = module.terraform_layer_context.primary_network_config.lb_config.ports["metrics"].frontend_port
    platform_harbor_upstream_listen_ip    = local.harbor_listen_ip
    platform_harbor_upstream_cluster_ips  = local.harbor_node_ips
  }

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

    spire_trust_domain             = local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain
    spire_workload_spiffe_id       = local.spiffe_workload_id
    spire_cluster_name             = module.terraform_layer_context.cluster_identity.cluster_name
    spire_child_join_token_kv_path = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["spire"]["child"].join_token
    spire_child_agent_ip           = local.state.provision_spire_child.spire_child_agent_endpoint.address
    spire_child_agent_port         = tostring(local.state.provision_spire_child.spire_child_agent_endpoint.port)
    spire_child_kubeconfig_kv_path = local.state.provision_spire_child.spire_child_registrar_kv_path
    vault_agent_jwt_audience       = local.tenant_login.audience

    # The join tokens and the registrar kubeconfig of the SPIRE Child live in the Downstream KV.
    vault_operator_url              = local.state.security_vault_downstream_tenants.vault_downstream_url
    vault_operator_ca_cert_path     = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    vault_operator_client_cert_path = ""
    vault_operator_client_key_path  = ""
    vault_operator_wrapper          = local.terraform_operator.wrapper_name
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
