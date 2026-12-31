
output "pki_issuer" {
  description = "Downstream intermediate PKI issuer mount path and Base64-encoded signed certificate."
  value = {
    mount_path = vault_mount.pki_issuer.path
    cert_b64   = base64encode(vault_pki_secret_backend_root_sign_intermediate.pki_issuer_signed.certificate)
  }
}

# Transitional Expand-Contract shims; removed after layer callers migrate.
output "pki_issuer_mount_path" {
  description = "Deprecated flat mount path superseded by pki_issuer.mount_path."
  value       = vault_mount.pki_issuer.path
}

output "pki_issuer_cert_b64" {
  description = "Deprecated flat signed intermediate CA certificate superseded by pki_issuer.cert_b64."
  value       = base64encode(vault_pki_secret_backend_root_sign_intermediate.pki_issuer_signed.certificate)
}

output "pki_leaf_roles" {
  description = "Map of provisioned PKI Roles with encapsulated attributes"
  value = {
    for k, v in vault_pki_secret_backend_role.pki_leaf_roles : k => {
      id              = v.id
      name            = v.name
      allowed_domains = v.allowed_domains
    }
  }
}

output "auth_backend_paths" {
  description = "Map of enabled Auth Backend paths"
  value       = { for k, v in vault_auth_backend.kubernetes : k => v.path }
}
