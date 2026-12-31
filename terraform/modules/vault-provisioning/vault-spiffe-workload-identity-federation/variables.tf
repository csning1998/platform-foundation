
variable "auth_config" {
  description = "JWT auth backend role binding parameters for a SPIFFE workload identity."
  type = object({
    backend_path = optional(string)
    role_name    = optional(string)
    spiffe_id    = optional(string)
    audience     = optional(string)
  })
  default = {}

  validation {
    condition     = try(coalesce(var.auth_config.backend_path, var.auth_backend_path), "") != ""
    error_message = "auth_config.backend_path must be a non-empty string."
  }

  validation {
    condition     = try(coalesce(var.auth_config.role_name, var.auth_role_name), "") != ""
    error_message = "auth_config.role_name must be a non-empty string."
  }

  validation {
    condition     = try(coalesce(var.auth_config.spiffe_id, var.spiffe_id), "") != ""
    error_message = "auth_config.spiffe_id must be a non-empty string."
  }
}

variable "token_config" {
  description = "Token policy and lifetime constraints applied to issued Vault tokens."
  type = object({
    policies = optional(list(string))
    ttl      = optional(number)
    max_ttl  = optional(number)
  })
  default = {}

  validation {
    condition     = length(coalesce(var.token_config.policies, var.token_policies, [])) > 0
    error_message = "token_config.policies must name at least one policy."
  }
}

# Transitional Expand-Contract shims; removed after callers migrate.
variable "auth_role_name" {
  description = "Deprecated flat role name superseded by auth_config.role_name."
  type        = string
  default     = null
}

variable "auth_backend_path" {
  description = "Deprecated flat backend mount path superseded by auth_config.backend_path."
  type        = string
  default     = null
}

variable "spiffe_id" {
  description = "Deprecated flat SPIFFE ID superseded by auth_config.spiffe_id."
  type        = string
  default     = null
}

variable "audience" {
  description = "Deprecated flat JWT audience superseded by auth_config.audience."
  type        = string
  default     = null
}

variable "token_policies" {
  description = "Deprecated flat token policies list superseded by token_config.policies."
  type        = list(string)
  default     = null
}

variable "token_ttl" {
  description = "Deprecated flat token TTL superseded by token_config.ttl."
  type        = number
  default     = null
}

variable "token_max_ttl" {
  description = "Deprecated flat token max TTL superseded by token_config.max_ttl."
  type        = number
  default     = null
}
