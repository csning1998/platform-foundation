
# VM runtime resources gated by is_runtime_talos.
locals {
  # Configures VM Vault Agent workload authentication using SPIRE Child JWT-SVID credentials.
  tenant_login = local.state.security_vault_downstream_tenants.vault_downstream_tenants.tenant_login[module.terraform_layer_context.primary.identity.cluster_name]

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

  spire_parent       = local.state.platform_spire_parent.spire_agent_bootstrap
  spiffe_workload_id = "spiffe://${local.spire_parent.trust_domain}/${local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code}/${module.terraform_layer_context.primary.context.s_name}/${module.terraform_layer_context.primary.context.c_name}"

  ansible_template_vars = {
    service_identifier               = module.terraform_layer_context.primary.context.s_name
    platform_keycloak_fqdn           = module.terraform_layer_context.primary.fqdn
    platform_keycloak_service_domain = module.terraform_layer_context.primary.identity.cluster_name
    platform_keycloak_vip            = module.terraform_layer_context.primary.network_config.service_vip_config.vip
    platform_keycloak_port           = module.terraform_layer_context.primary.network_config.service_vip_config.ports["https"].frontend_port
    vault_vip                        = module.terraform_layer_context.vault_downstream.service_vip
    utils_asymmetric_routing_mss     = module.terraform_layer_context.network.global_mss

    platform_keycloak_cluster_ips = [
      for comp_name, comp_config in var.service_config : [
        for node_suffix, node_data in comp_config.nodes :
        cidrhost(module.terraform_layer_context.primary.network_config.network.hostonly.cidr, node_data.ip_suffix)
      ]
    ][0]

    access_scope = module.terraform_layer_context.primary.network_config.network.hostonly.cidr
    service_name = module.terraform_layer_context.primary.context.s_name
  }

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
    platform_keycloak_credential_kv_path = local.downstream_kv_paths["keycloak"]["frontend"].app
    vault_access                         = jsonencode(local.vault_access)

    spire_trust_domain             = local.spire_parent.trust_domain
    spire_workload_spiffe_id       = local.spiffe_workload_id
    spire_cluster_name             = module.terraform_layer_context.primary.identity.cluster_name
    spire_child_join_token_kv_path = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths["spire"]["child"].join_token

    spire_child_agent_ip               = local.state.provision_spire_child.spire_child_agent_endpoint.address
    spire_child_agent_port             = tostring(local.state.provision_spire_child.spire_child_agent_endpoint.port)
    spire_child_api_server_url         = local.state.provision_spire_child.spire_child_api_server.url
    spire_child_api_server_ca_cert_b64 = local.state.provision_spire_child.spire_child_api_server.ca_cert_b64
    spire_child_jwt_audience           = local.state.provision_spire_child.spire_child_api_server.jwt_audience
    spire_child_jwt_spiffe_id          = "spiffe://${local.spire_parent.trust_domain}/${local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code}/terraform-operator/spire/child"
    spire_attestation_mode             = "x509pop"
    spire_x509pop_node_alias_spiffe_id = "spiffe://${local.spire_parent.trust_domain}/${local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code}/${module.terraform_layer_context.primary.identity.cluster_name}"
    spire_x509pop_subject_cn           = "${module.terraform_layer_context.primary.identity.cluster_name}.${local.spire_parent.trust_domain}"
    spire_x509pop_pki_mount            = local.state.security_vault_downstream_tenants.spire_node_pki.mount_path
    spire_x509pop_pki_role             = local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code
    vault_agent_jwt_audience           = local.tenant_login.audience

    vault_agent_common_name = local.vault_agent_identity.common_name
    # Points vault_operator_* at Downstream Vault where SPIRE Child secrets live.
    vault_operator_url              = local.state.security_vault_downstream_tenants.vault_downstream_url
    vault_operator_ca_cert_path     = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    vault_operator_client_cert_path = ""
    vault_operator_client_key_path  = ""
    vault_operator_wrapper          = local.terraform_operator.wrapper_name
    vault_operator_role_name        = local.terraform_operator.role_name
    vault_operator_auth_mount       = local.terraform_operator.auth_mount
  }
}

module "establish_platform_keycloak_generic_cluster" {
  source = "../../modules/kvm-provisioning/orchestrate/linux-generic-cluster"

  count = local.is_runtime_talos ? 0 : 1
  paths_config = {
    ansible_root = local.state.foundation_libvirt_resources.foundation_paths.ansible_root
    scripts_root = local.state.foundation_libvirt_resources.foundation_paths.scripts_root
    ssh_config   = local.state.foundation_libvirt_resources.foundation_ssh.config_paths[module.terraform_layer_context.primary.identity.cluster_name]
  }

  cluster_identity           = module.terraform_layer_context.primary.identity
  node_identities            = module.terraform_layer_context.compute.node_identities
  topology_cluster           = module.terraform_layer_context.compute.topology_cluster
  network_infrastructure_map = module.terraform_layer_context.network.infrastructure_map
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure
  vault_agent_identity       = local.vault_agent_identity

  # credentials_system merges per-cluster foundation SSH keys with shared Vault baseline guest credentials.
  credentials_system = merge(module.terraform_layer_context.compute.guest_vm_credentials, {
    ssh_private_key_path = local.state.foundation_libvirt_resources.foundation_ssh.identity_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
    ssh_public_key_path  = local.state.foundation_libvirt_resources.foundation_ssh.public_key_paths[module.terraform_layer_context.primary.identity.cluster_name]
  })
  ansible_generic_config = {
    template_vars = local.ansible_template_vars
    extra_vars    = local.ansible_extra_vars
  }
}
