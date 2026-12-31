
output "jwt_auth_role" {
  description = "Created Vault JWT auth backend role metadata."
  value = {
    role_name = vault_jwt_auth_backend_role.this.role_name
  }
}
