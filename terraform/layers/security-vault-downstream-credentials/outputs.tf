
# This output exposes non-secret KV coordinates by stripping the module-level sensitive mark.
output "credential_paths" {
  description = "Downstream Vault KV mount and path of every generated credential, keyed by service name."
  value = {
    keycloak_frontend        = { mount = nonsensitive(module.credential_keycloak_frontend.secret.mount), path = nonsensitive(module.credential_keycloak_frontend.secret.path) }
    harbor_upstream_frontend = { mount = nonsensitive(module.credential_harbor_upstream_frontend.secret.mount), path = nonsensitive(module.credential_harbor_upstream_frontend.secret.path) }
    cilium_hubble_ui         = { mount = nonsensitive(module.credential_cilium_hubble_ui.secret.mount), path = nonsensitive(module.credential_cilium_hubble_ui.secret.path) }
    keycloak_oidc_users      = { mount = nonsensitive(module.credential_keycloak_oidc_users.secret.mount), path = nonsensitive(module.credential_keycloak_oidc_users.secret.path) }
  }
}
