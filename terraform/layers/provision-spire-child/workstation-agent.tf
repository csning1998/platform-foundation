
# This module installs the workstation SPIRE Child agent and registers post-Child operator JWT-SVID wrappers.
module "workstation_child_agent" {
  source = "../../modules/kvm-provisioning/configure/ansible-runner"

  depends_on = [
    helm_release.spire_nested,
    kubernetes_role_binding_v1.spire_parent_operator,
    vault_jwt_auth_backend_role.operator,
  ]

  status_trigger = local.workstation_agent_status_trigger
  ansible_config = merge(local.workstation_agent_ansible_config, {
    playbook_paths = [
      "${local.ansible_config.root_path}/playbooks/playbook_host_terraform_operator.yaml"
    ]
    tags = ["spire_agent_child", "terraform_operator_identity", "terraform_operator_verify"]
  })
  inventory_data = local.workstation_agent_inventory_data
  extra_vars     = local.workstation_agent_extra_vars
}

locals {
  # workstation_cluster_name matches the workstation cluster name registered by provision-spire-parent on both SPIRE servers.
  workstation_cluster_name = "host-terraform-operator"

  # This map grants external owners a /<owner>/terraform-operator/bootstrap identity to obtain their initial Child JWT-SVID.
  external_owner_bootstrap_operators = {
    for owner, o in local.external_owners : owner => {
      spiffe_path = "/${owner}/terraform-operator/bootstrap"
    }
  }
  workstation_operators = merge(
    { for name, operator in local.spire_child_jwt_auth.operators : name => { spiffe_path = operator.spiffe_path } },
    local.external_owner_bootstrap_operators,
  )

  # Converges all five platform-foundation operator identities onto one dual-socket wrapper.
  platform_foundation_wrapper_name = "spire-fetch-${local.spire_child_owner_code}"
  platform_foundation_service_user = "svc-${local.spire_child_owner_code}"
  platform_foundation_parent_spiffe_paths = sort([
    for _, operator in local.state.provision_spire_parent.terraform_operator : operator.spiffe_path
  ])
  workstation_service_user_map = {
    for name, operator in local.workstation_operators :
    name => (!contains(keys(local.external_owner_bootstrap_operators), name) && startswith(operator.spiffe_path, "/${local.spire_child_owner_code}/") ? local.platform_foundation_service_user : "svc-${name}")
  }
  workstation_wrapper_name_map = {
    for name, operator in local.workstation_operators :
    name => (!contains(keys(local.external_owner_bootstrap_operators), name) && startswith(operator.spiffe_path, "/${local.spire_child_owner_code}/") ? local.platform_foundation_wrapper_name : "spire-fetch-${name}")
  }
  workstation_parent_spiffe_paths_map = {
    for name, operator in local.workstation_operators :
    name => (!contains(keys(local.external_owner_bootstrap_operators), name) && startswith(operator.spiffe_path, "/${local.spire_child_owner_code}/") ? local.platform_foundation_parent_spiffe_paths : [])
  }

  workstation_agent_ansible_config = {
    root_path      = local.ansible_config.root_path
    inventory_file = "inventory-provision-spire-child-workstation-agent.yaml"
  }

  workstation_agent_inventory_data = {
    all = {
      hosts = {
        "${local.workstation_cluster_name}-workstation" = {
          ansible_connection = "local"
          node_role          = "host_terraform_operator"
        }
      }
      vars = {
        ansible_python_interpreter = "/usr/bin/python3"
      }
    }
  }

  # workstation_agent_extra_vars passes direct JWT-SVID Child API coordinates.
  workstation_agent_extra_vars = {
    spire_cluster_name                       = local.workstation_cluster_name
    spire_trust_domain                       = local.spiffe_trust_domain
    spire_child_agent_ip                     = local.spire_child_agent_vip
    spire_child_agent_port                   = tostring(local.spire_child_agent_port)
    spire_child_api_server_url               = local.spire_child_api_server_vip_url
    spire_child_api_server_ca_cert_b64       = base64encode(data.kubernetes_config_map_v1.root_ca.data["ca.crt"])
    spire_child_jwt_audience                 = local.state.platform_spire_child.spire_child_endpoints.kubernetes_jwt_audience
    spire_child_jwt_spiffe_id                = "spiffe://${local.spiffe_trust_domain}/${local.spire_child_owner_code}/terraform-operator/spire/child"
    spire_child_join_token_kv_path           = local.state.platform_spire_child.foundation_vault_path.kv_paths["spire"]["child"].join_token
    spire_jwt_issuer                         = local.spire_child_jwt_issuer
    spire_child_attestation_mode             = "x509pop"
    spire_child_x509pop_node_alias_spiffe_id = "spiffe://${local.spiffe_trust_domain}/${local.spire_child_owner_code}/workstation-child-agent"
    spire_child_x509pop_subject_cn           = "${local.spire_child_owner_code}-workstation.${local.spiffe_trust_domain}"
    spire_child_x509pop_pki_mount            = local.state.security_vault_downstream_tenants.spire_node_pki.mount_path
    spire_child_x509pop_pki_role             = local.spire_child_owner_code
    spire_child_x509pop_ca_cert_b64          = base64encode(local.state.security_vault_downstream_pki.spire_node_pki.ca_cert_pem)
    spire_child_trust_bundle_b64             = base64encode(local.spire_child_trust_bundle_pem)

    # This audience matches the Child mount audience for operator identities attesting through the Child agent.
    utils_terraform_operator_identity_spire_instance    = "child"
    utils_terraform_operator_identity_spire_server_kind = "child"
    utils_terraform_operator_identity_jwt_audience      = local.spire_child_jwt_auth.audience
    # Keep Parent Vault audience "vault" alongside Child Vault and Child Kubernetes API audiences.
    utils_terraform_operator_identity_allowed_audiences_override = jsonencode(distinct([
      "vault",
      local.spire_child_jwt_auth.audience,
      local.state.platform_spire_child.spire_child_endpoints.kubernetes_jwt_audience,
    ]))
    # Order owner-wrapper identities first so Block D upgrades shared sudoers before Block F calls the wrapper.
    utils_terraform_operator_identity_names = jsonencode(concat(
      sort([for name in keys(local.workstation_operators) : name if local.workstation_wrapper_name_map[name] == local.platform_foundation_wrapper_name]),
      sort([for name in keys(local.workstation_operators) : name if local.workstation_wrapper_name_map[name] != local.platform_foundation_wrapper_name]),
    ))
    utils_terraform_operator_identity_spiffe_paths            = jsonencode({ for name, operator in local.workstation_operators : name => operator.spiffe_path })
    utils_terraform_operator_identity_service_user_map        = jsonencode(local.workstation_service_user_map)
    utils_terraform_operator_identity_wrapper_name_map        = jsonencode(local.workstation_wrapper_name_map)
    utils_terraform_operator_identity_parent_spiffe_paths_map = jsonencode(local.workstation_parent_spiffe_paths_map)

    vault_operator_url          = local.state.security_vault_downstream_tenants.vault_downstream_url
    vault_operator_ca_cert_path = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    # The Downstream Vault takes no Proxy client certificate.
    vault_operator_client_cert_path = ""
    vault_operator_client_key_path  = ""
    vault_operator_wrapper          = local.terraform_operator.wrapper_name
    vault_operator_spiffe_id        = local.state.provision_spire_parent.terraform_operator["spire-child"].spiffe_path
    vault_operator_role_name        = local.terraform_operator.role_name
    vault_operator_auth_mount       = local.terraform_operator.auth_mount
  }

  # Reruns installation when the agent endpoint, Child API CA, or operator list changes.
  workstation_agent_status_trigger = {
    agent_endpoint     = "${local.spire_child_agent_vip}:${local.spire_child_agent_port}"
    api_server_ca_hash = sha256(data.kubernetes_config_map_v1.root_ca.data["ca.crt"])
    trust_bundle_hash  = sha256(local.spire_child_trust_bundle_pem)
    trust_domain       = local.spiffe_trust_domain
    operators          = local.workstation_operators
    wrapper_name_map   = local.workstation_wrapper_name_map
    service_user_map   = local.workstation_service_user_map
    parent_spiffe_map  = local.workstation_parent_spiffe_paths_map
  }
}
