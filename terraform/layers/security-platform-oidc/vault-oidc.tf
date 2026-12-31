resource "vault_jwt_auth_backend" "keycloak" {
  provider              = vault.downstream
  description           = "OIDC Auth Backend for Keycloak"
  path                  = "oidc"
  type                  = "oidc"
  oidc_discovery_url    = local.keycloak_oidc_issuer
  oidc_discovery_ca_pem = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
  oidc_client_id        = local.vault_oidc_client_id
  oidc_client_secret_wo = ephemeral.vault_kv_secret_v2.vault_oidc_client.data["client_secret"]

  oidc_client_secret_wo_version = 1

  tune {
    listing_visibility = "unauth"
    default_lease_ttl  = "1h"
    max_lease_ttl      = "24h"
  }
}

# bound_claims restricts login explicitly to tokens carrying an allowed Vault client role.
resource "vault_jwt_auth_backend_role" "keycloak_user" {
  provider             = vault.downstream
  backend              = vault_jwt_auth_backend.keycloak.path
  role_name            = "keycloak-user"
  token_policies       = ["default"]
  user_claim           = "preferred_username"
  groups_claim         = "roles"
  role_type            = "oidc"
  verbose_oidc_logging = true

  bound_claims = {
    roles = local.vault_allowed_roles_csv
  }

  allowed_redirect_uris = local.state.security_keycloak_oidc.vault_redirect_uris
}

resource "vault_identity_group" "management_groups" {
  provider = vault.downstream
  for_each = local.state.security_vault_downstream_pki.vault_downstream_pki_management_policies

  name     = "keycloak-${replace(each.key, "oidc-", "")}s"
  type     = "external"
  policies = [each.value]

  metadata = {
    source = "keycloak"
  }
}

resource "vault_identity_group_alias" "management_group_aliases" {
  provider = vault.downstream
  for_each = local.state.security_vault_downstream_pki.vault_downstream_pki_management_policies

  name           = replace(each.key, "oidc-", "")
  mount_accessor = vault_jwt_auth_backend.keycloak.accessor
  canonical_id   = vault_identity_group.management_groups[each.key].id
}
