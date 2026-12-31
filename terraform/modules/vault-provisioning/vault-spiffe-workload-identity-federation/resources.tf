
terraform {
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
  }
}

# This role expects pre-created policies because splitting policy and role ownership prevents privilege escalation.
resource "vault_jwt_auth_backend_role" "this" {
  backend         = var.auth_config.backend_path
  role_name       = var.auth_config.role_name
  role_type       = "jwt"
  bound_audiences = [var.auth_config.audience]
  bound_subject   = var.auth_config.spiffe_id
  user_claim      = "sub"
  token_policies  = concat(["default"], var.token_config.policies)
  token_ttl       = var.token_config.ttl
  token_max_ttl   = var.token_config.max_ttl
}
