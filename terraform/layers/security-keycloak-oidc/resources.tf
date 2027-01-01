
# On the Talos runtime the realm waits for the Keycloak rollout of runtime-talos.tf, and the module is absent on the VM runtime.
resource "keycloak_realm" "infra_realm" {
  depends_on = [module.manifest_keycloak]

  realm             = local.keycloak_realm_id
  enabled           = true
  display_name      = "Infrastructure Centralized Identity"
  display_name_html = "<b>Infrastructure Centralized Identity</b>"

  login_with_email_allowed = true
  reset_password_allowed   = true
  remember_me              = true
  organizations_enabled    = true

  internationalization {
    supported_locales = ["en", "zh-CN"]
    default_locale    = "en"
  }
}

resource "keycloak_organization" "organizations" {
  for_each = { for k, v in var.keycloak_groups : k => v if v.parent == null && lookup(v.attributes, "type", "") == "org" }

  realm = keycloak_realm.infra_realm.id
  name  = each.key
  alias = each.key

  domain {
    name     = lookup(each.value.attributes, "domain", "${each.key}.${local.state.foundation_libvirt_resources.foundation_network_global.domain_suffix}")
    verified = true
  }
}

# This mapper injects the target audience claim required by Vault OIDC backend token verification.
resource "keycloak_openid_audience_protocol_mapper" "vault_audience" {
  realm_id  = keycloak_realm.infra_realm.id
  client_id = keycloak_openid_client.clients["vault_frontend"].id
  name      = "audience-mapper"

  included_custom_audience = "vault-infra"
  add_to_id_token          = true
  add_to_access_token      = true
}

resource "keycloak_group" "root_groups" {
  for_each = { for k, v in var.keycloak_groups : k => v if v.parent == null }
  realm_id = keycloak_realm.infra_realm.id
  name     = each.key

  attributes = each.value.attributes
}

resource "keycloak_group" "subgroups" {
  for_each  = { for k, v in var.keycloak_groups : k => v if v.parent != null }
  realm_id  = keycloak_realm.infra_realm.id
  name      = each.key
  parent_id = keycloak_group.root_groups[each.value.parent].id

  attributes = each.value.attributes
}

resource "keycloak_user" "users" {
  for_each       = var.oidc_users
  realm_id       = keycloak_realm.infra_realm.id
  username       = each.value.username
  enabled        = true
  email          = each.value.email
  first_name     = each.value.first_name
  last_name      = each.value.last_name
  email_verified = true

  initial_password {
    value     = data.vault_kv_secret_v2.oidc_user_initial_passwords[0].data[each.key]
    temporary = true
  }

  # Keycloak appends UPDATE_PASSWORD when temporary = true; ignore drift after initial provisioning.
  lifecycle {
    ignore_changes = [required_actions]
  }
}

resource "keycloak_user_groups" "user_assignments" {
  for_each = var.oidc_users
  realm_id = keycloak_realm.infra_realm.id
  user_id  = keycloak_user.users[each.key].id

  group_ids = [
    for g in each.value.groups : local.keycloak_all_group_ids[g]
  ]
}
