
# depends_on orders Vault JWT auth after helm_release.spire_nested because Vault fetches the OIDC discovery document at creation.
resource "vault_jwt_auth_backend" "spire_child" {
  provider   = vault.downstream
  depends_on = [helm_release.spire_nested]

  description = "Tenant workload JWT-SVID federation via the OIDC Discovery Provider of the SPIRE Child"
  path        = local.spire_child_jwt_auth.mount_path
  type        = "jwt"

  oidc_discovery_url    = local.spire_child_jwt_issuer
  oidc_discovery_ca_pem = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
  bound_issuer          = local.spire_child_jwt_issuer

  tune {
    listing_visibility = "unauth"
    default_lease_ttl  = "15m"
    max_lease_ttl      = "1h"
  }
}

# These roles assign tenant policies declared by security-vault-downstream-tenants without defining them here.
resource "vault_jwt_auth_backend_role" "tenant" {
  provider = vault.downstream
  for_each = local.spire_child_jwt_auth.tenants

  backend         = vault_jwt_auth_backend.spire_child.path
  role_name       = each.key
  role_type       = "jwt"
  bound_audiences = [local.spire_child_jwt_auth.audience]
  bound_subject   = each.value.spiffe_id
  user_claim      = "sub"
  token_policies  = [each.value.policy_name]
  token_ttl       = 15 * 60
  token_max_ttl   = 60 * 60
}

# These roles assign post-Child operator policies declared by security-vault-downstream-tenants without defining them here.
resource "vault_jwt_auth_backend_role" "operator" {
  provider = vault.downstream
  for_each = local.spire_child_jwt_auth.operators

  backend         = vault_jwt_auth_backend.spire_child.path
  role_name       = each.key
  role_type       = "jwt"
  bound_audiences = [local.spire_child_jwt_auth.audience]
  bound_subject   = each.value.spiffe_id
  user_claim      = "sub"
  token_policies  = [each.value.policy_name]
  token_ttl       = 15 * 60
  token_max_ttl   = 60 * 60
}

data "kubernetes_config_map_v1" "spire_bundle" {
  depends_on = [helm_release.spire_nested]

  metadata {
    name      = "spire-bundle-downstream"
    namespace = kubernetes_namespace_v1.spire_system.metadata[0].name
  }
}

locals {
  spire_child_controller_manager_class_name = "${local.spire_child_chart.server_namespace}-spire"
  spire_child_trust_bundle_pem = join("\n", flatten([
    for k in jsondecode(data.kubernetes_config_map_v1.spire_bundle.data["bundle.spiffe"]).keys : [
      for der_b64 in lookup(k, "x5c", []) :
      "-----BEGIN CERTIFICATE-----\n${join("\n", [for i in range(0, length(der_b64), 64) : substr(der_b64, i, 64)])}\n-----END CERTIFICATE-----"
    ]
    if lookup(k, "use", "") == "x509-svid"
  ]))
}

resource "vault_kv_secret_v2" "registry_spire_child_endpoints" {
  provider = vault.downstream

  mount = local.state.security_vault_downstream_tenants.vault_downstream_tenants.registry_mount
  name  = "platform/spire-child/endpoints"
  data_json = jsonencode({
    trust_domain                  = local.spiffe_trust_domain
    server_spiffe_id              = local.spiffe_workload_id.child_server
    agent_vip                     = local.spire_child_agent_vip
    agent_port                    = local.spire_child_agent_port
    oidc_vip                      = local.spire_child_oidc_vip
    oidc_issuer                   = local.spire_child_jwt_issuer
    metrics_vip                   = local.spire_child_metrics_vip
    metrics_port                  = 9988
    jwt_audience                  = local.spire_child_jwt_auth.audience
    jwt_auth_mount                = vault_jwt_auth_backend.spire_child.path
    kubernetes_operator_group     = local.state.platform_spire_child.spire_child_endpoints.kubernetes_operator_group
    api_server_jwt_audience       = local.state.platform_spire_child.spire_child_endpoints.kubernetes_jwt_audience
    api_server_url                = local.spire_child_api_server_vip_url
    api_server_ca_cert_b64        = base64encode(data.kubernetes_config_map_v1.root_ca.data["ca.crt"])
    controller_manager_class_name = local.spire_child_controller_manager_class_name
    trust_bundle_pem              = local.spire_child_trust_bundle_pem
  })
}
