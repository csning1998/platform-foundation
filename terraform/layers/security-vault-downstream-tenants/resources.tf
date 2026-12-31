
resource "vault_mount" "kv" {
  provider = vault.downstream

  path = "secret"
  type = "kv-v2"
}

resource "vault_mount" "registry" {
  provider = vault.downstream

  path        = "registry"
  type        = "kv-v2"
  description = "Cross-owner non-secret platform runtime facts published by platform-foundation"
}

resource "vault_kv_secret_v2" "registry_vault_downstream_endpoints" {
  provider = vault.downstream

  mount = vault_mount.registry.path
  name  = "platform/vault-downstream/endpoints"
  data_json = jsonencode({
    endpoint    = local.downstream_vault_config.endpoint
    fqdn        = local.state.platform_vault_downstream_frontend.listener_identity.common_name
    service_vip = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.service_vip
    api_port    = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.api_port
    node_ips = (
      local.state.platform_vault_downstream_frontend.talos_cluster.enabled
      ? [
        for k in sort(keys(local.state.platform_vault_downstream_frontend.talos_cluster.hostonly_addresses)) :
        local.state.platform_vault_downstream_frontend.talos_cluster.hostonly_addresses[k]
      ]
      : local.state.platform_vault_downstream_frontend.generic_cluster.node_ips
    )
    pki_mount_path      = local.downstream_vault_config.pki_mount_path
    node_pki_mount_path = local.node_pki_mount
    jwt_auth_mount      = local.spire_child_jwt_auth.mount_path
    jwt_audience        = local.spire_child_jwt_auth.audience
    kv_mount            = vault_mount.kv.path
    registry_mount      = vault_mount.registry.path
  })
}

resource "vault_kv_secret_v2" "registry_platform_owner" {
  provider = vault.downstream
  for_each = local.external_owners

  mount = vault_mount.registry.path
  name  = "platform/owners/${each.key}"
  data_json = jsonencode({
    pki_mount         = each.value.pki_mount_path
    pki_role          = each.key
    node_pki_mount    = local.node_pki_mount
    node_pki_role     = each.key
    operator_role     = each.value.operator_role
    workload_role     = each.value.workload_role
    registrar_kv_path = local.foundation_kv_paths["spire"]["child"].registrar
  })
}

resource "vault_kv_secret_v2" "registry_obs_target_spire_parent" {
  provider = vault.downstream

  mount = vault_mount.registry.path
  name  = "platform/observability-targets/spire-parent"
  data_json = jsonencode({
    node_ips     = local.state.platform_spire_parent.generic_cluster.node_exporter_targets.ips
    metrics_port = 9988
  })
}

resource "vault_kv_secret_v2" "registry_obs_target_haproxy_frontend" {
  provider = vault.downstream

  mount = vault_mount.registry.path
  name  = "platform/observability-targets/haproxy-frontend"
  data_json = jsonencode({
    node_ips   = local.state.platform_haproxy_frontend.node_exporter_targets.ips
    stats_port = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.state.foundation_libvirt_resources.foundation_topology.identity["haproxy"]["frontend"].cluster_name].service_vip_config.ports["stats"].frontend_port
  })
}

# Downstream Vault uses the SPIRE Parent mount for workstation logins because SPIRE Parent precedes Downstream Vault.
resource "vault_jwt_auth_backend" "spire_parent" {
  provider = vault.downstream

  description = "JWT-SVID federation via the OIDC Discovery Provider of the SPIRE Parent"
  path        = local.state.platform_spire_parent.spire_oidc.auth_backend_path
  type        = "jwt"

  oidc_discovery_url    = local.state.platform_spire_parent.spire_oidc.discovery_url
  oidc_discovery_ca_pem = local.state.platform_spire_parent.spire_oidc.discovery_ca_cert_pem
  bound_issuer          = local.state.platform_spire_parent.spire_oidc.discovery_url

  tune {
    listing_visibility = "unauth"
    default_lease_ttl  = "15m"
    max_lease_ttl      = "1h"
  }
}

resource "vault_policy" "tenant" {
  provider = vault.downstream
  for_each = local.tenants

  name   = each.key
  policy = jsonencode({ path = local.tenant_policy_paths[each.key] })
}

# This resource creates only Parent tenant roles because provision-spire-child manages Child tenant roles.
resource "vault_jwt_auth_backend_role" "tenant" {
  provider = vault.downstream
  for_each = { for name, t in local.tenants : name => t if t.issuer == "parent" }

  backend         = local.jwt_auth.parent.mount_path
  role_name       = each.key
  role_type       = "jwt"
  bound_audiences = [local.jwt_auth.parent.audience]
  bound_subject   = each.value.spiffe_id
  user_claim      = "sub"
  token_policies  = [vault_policy.tenant[each.key].name]
  token_ttl       = 15 * 60
  token_max_ttl   = 60 * 60
}

resource "vault_policy" "operator" {
  provider = vault.downstream

  name   = local.tenant_operator.role_name
  policy = jsonencode({ path = local.operator_policy_paths })
}

resource "vault_jwt_auth_backend_role" "operator" {
  provider = vault.downstream

  backend         = local.jwt_auth.parent.mount_path
  role_name       = local.tenant_operator.role_name
  role_type       = "jwt"
  bound_audiences = [local.jwt_auth.parent.audience]
  bound_subject   = "spiffe://${local.spiffe_trust_domain}${local.tenant_operator.spiffe_path}"
  user_claim      = "sub"

  token_policies = [vault_policy.operator.name]
  token_ttl      = 15 * 60
  token_max_ttl  = 60 * 60
}
