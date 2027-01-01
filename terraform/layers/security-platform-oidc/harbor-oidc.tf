
# Disables auto-onboarding so users without an explicit Harbor role mapping cannot create accounts.
resource "harbor_config_auth" "main" {
  auth_mode                     = "oidc_auth"
  primary_auth_mode             = true
  oidc_name                     = "Keycloak"
  oidc_endpoint                 = local.keycloak_oidc_issuer
  oidc_client_id                = local.harbor_oidc_client_id
  oidc_client_secret_wo         = ephemeral.vault_kv_secret_v2.harbor_oidc_client.data["client_secret"]
  oidc_client_secret_wo_version = 1
  oidc_scope                    = "openid,profile,email"
  oidc_verify_cert              = true
  oidc_auto_onboard             = false
  oidc_user_claim               = "preferred_username"
  oidc_groups_claim             = "roles"
  oidc_admin_group              = "admin"
}

resource "harbor_group" "infra_admins" {
  group_name = "admin"
  group_type = 3
}
