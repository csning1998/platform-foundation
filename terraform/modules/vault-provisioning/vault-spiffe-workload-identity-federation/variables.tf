
variable "auth_config" {
  description = "JWT auth backend role binding parameters for a SPIFFE workload identity."
  type = object({
    backend_path = string
    role_name    = string
    spiffe_id    = string
    audience     = optional(string, "vault")
  })
}

variable "token_config" {
  description = "Token policy and lifetime constraints applied to issued Vault tokens."
  type = object({
    policies = list(string)
    ttl      = optional(number, 3600)
    max_ttl  = optional(number, 86400)
  })

  validation {
    condition     = length(var.token_config.policies) > 0
    error_message = "token_config.policies must name at least one policy."
  }
}
