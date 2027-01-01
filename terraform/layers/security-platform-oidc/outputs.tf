output "vault_oidc" {
  description = "Downstream Vault OIDC mount and role metadata."
  value = {
    mount_path = vault_jwt_auth_backend.keycloak.path
    role_name  = vault_jwt_auth_backend_role.keycloak_user.role_name
  }
}

output "hubble_ui_oidc" {
  description = "Hubble UI oauth2-proxy Helm release metadata."
  value       = module.helm_chart_oauth2_proxy.release
}
