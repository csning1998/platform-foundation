
output "jwt_auth_role" {
  description = "Created Vault JWT auth backend role metadata."
  value = {
    role_name = vault_jwt_auth_backend_role.this.role_name
  }
}

# Transitional Expand-Contract shim; removed after callers migrate.
output "role_name" {
  description = "Deprecated flat role name superseded by jwt_auth_role.role_name."
  value       = vault_jwt_auth_backend_role.this.role_name
}
