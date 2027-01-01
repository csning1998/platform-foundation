# Realm audit logging, conditional OTP for admin roles, and break-glass role marking.
locals {
  mfa_admin_client_roles = {
    "vault_frontend"           = ["admin"]
    "harbor-upstream-frontend" = ["admin"]
  }

  mfa_admin_groups = distinct(flatten([
    for client_key, role_names in local.mfa_admin_client_roles : [
      for role_name in role_names :
      lookup(lookup(var.client_role_grants, client_key, {}), role_name, [])
    ]
  ]))
}

resource "keycloak_realm_events" "audit" {
  realm_id = keycloak_realm.infra_realm.id

  events_enabled               = true
  events_expiration            = 60 * 60 * 24 * 30 # 30 days
  admin_events_enabled         = true
  admin_events_details_enabled = true
  events_listeners             = ["jboss-logging"]

  enabled_event_types = [
    "LOGIN",
    "LOGIN_ERROR",
    "LOGOUT",
    "REGISTER",
    "UPDATE_PASSWORD",
    "UPDATE_TOTP",
    "REMOVE_TOTP",
    "CODE_TO_TOKEN",
    "USER_DISABLED_BY_PERMANENT_LOCKOUT",
    "UPDATE_CREDENTIAL",
  ]
}

resource "keycloak_required_action" "configure_totp" {
  realm_id       = keycloak_realm.infra_realm.id
  alias          = "CONFIGURE_TOTP"
  name           = "Configure OTP"
  enabled        = true
  default_action = false
}

resource "keycloak_role" "mfa_required" {
  realm_id    = keycloak_realm.infra_realm.id
  name        = "mfa-required"
  description = "Marks accounts required to satisfy conditional OTP authentication on browser login."
}

resource "keycloak_role" "break_glass" {
  realm_id    = keycloak_realm.infra_realm.id
  name        = "break-glass"
  description = "Marks emergency recovery accounts whose login and admin actions emit realm audit events."
}

resource "keycloak_group_roles" "mfa_required" {
  for_each = toset(local.mfa_admin_groups)

  realm_id   = keycloak_realm.infra_realm.id
  group_id   = local.keycloak_all_group_ids[each.value]
  role_ids   = [keycloak_role.mfa_required.id]
  exhaustive = false
}

resource "keycloak_authentication_flow" "browser_admin_mfa" {
  realm_id    = keycloak_realm.infra_realm.id
  alias       = "browser-admin-mfa"
  description = "Browser login flow enforcing conditional OTP for holders of realm role mfa-required."
}

resource "keycloak_authentication_execution" "browser_cookie" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_flow.browser_admin_mfa.alias
  authenticator     = "auth-cookie"
  requirement       = "ALTERNATIVE"
  priority          = 10
}

resource "keycloak_authentication_execution" "browser_idp_redirect" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_flow.browser_admin_mfa.alias
  authenticator     = "identity-provider-redirector"
  requirement       = "ALTERNATIVE"
  priority          = 20
}

resource "keycloak_authentication_subflow" "browser_forms" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_flow.browser_admin_mfa.alias
  alias             = "browser-admin-mfa-forms"
  provider_id       = "basic-flow"
  requirement       = "ALTERNATIVE"
  priority          = 30
}

resource "keycloak_authentication_execution" "browser_username_password" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_subflow.browser_forms.alias
  authenticator     = "auth-username-password-form"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_subflow" "browser_conditional_otp" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_subflow.browser_forms.alias
  alias             = "browser-admin-mfa-conditional-otp"
  provider_id       = "basic-flow"
  requirement       = "CONDITIONAL"
  priority          = 20
}

resource "keycloak_authentication_execution" "browser_condition_mfa_role" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_subflow.browser_conditional_otp.alias
  authenticator     = "conditional-user-role"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "browser_condition_mfa_role" {
  realm_id     = keycloak_realm.infra_realm.id
  execution_id = keycloak_authentication_execution.browser_condition_mfa_role.id
  alias        = "require-mfa-role"
  config = {
    condUserRole = keycloak_role.mfa_required.name
    negate       = "false"
  }
}

resource "keycloak_authentication_execution" "browser_otp_form" {
  realm_id          = keycloak_realm.infra_realm.id
  parent_flow_alias = keycloak_authentication_subflow.browser_conditional_otp.alias
  authenticator     = "auth-otp-form"
  requirement       = "REQUIRED"
  priority          = 20
}

resource "keycloak_authentication_bindings" "realm_flows" {
  realm_id     = keycloak_realm.infra_realm.id
  browser_flow = keycloak_authentication_flow.browser_admin_mfa.alias

  depends_on = [
    keycloak_authentication_execution.browser_cookie,
    keycloak_authentication_execution.browser_idp_redirect,
    keycloak_authentication_execution.browser_username_password,
    keycloak_authentication_execution_config.browser_condition_mfa_role,
    keycloak_authentication_execution.browser_otp_form,
  ]
}
