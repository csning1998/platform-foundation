
terraform {
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
  }
}

locals {
  auth_backend_path = coalesce(var.auth_config.backend_path, var.auth_backend_path)
  auth_role_name    = coalesce(var.auth_config.role_name, var.auth_role_name)
  spiffe_id         = coalesce(var.auth_config.spiffe_id, var.spiffe_id)
  audience          = coalesce(var.auth_config.audience, var.audience, "vault")
  token_policies    = coalesce(var.token_config.policies, var.token_policies)
  token_ttl         = coalesce(var.token_config.ttl, var.token_ttl, 3600)
  token_max_ttl     = coalesce(var.token_config.max_ttl, var.token_max_ttl, 86400)
}

# This role expects pre-created policies because splitting policy and role ownership prevents privilege escalation.
resource "vault_jwt_auth_backend_role" "this" {
  backend         = local.auth_backend_path
  role_name       = local.auth_role_name
  role_type       = "jwt"
  bound_audiences = [local.audience]
  bound_subject   = local.spiffe_id
  user_claim      = "sub"
  token_policies  = concat(["default"], local.token_policies)
  token_ttl       = local.token_ttl
  token_max_ttl   = local.token_max_ttl
}
