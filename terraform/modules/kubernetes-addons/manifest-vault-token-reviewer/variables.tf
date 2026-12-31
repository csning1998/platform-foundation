
variable "api_server_connection" {
  description = "Kubernetes API server address and CA certificate used for TokenReview callbacks."
  type = object({
    host    = string
    ca_cert = string
  })
}

variable "token_review_config" {
  description = "Auth mount path and client ServiceAccounts granted system:auth-delegator so each client authenticates TokenReview with its own projected JWT."
  type = object({
    auth_path = optional(string)
    delegator_subjects = optional(list(object({
      name      = string
      namespace = string
    })), [])
  })
  default = {}

  validation {
    condition     = length(trimspace(try(coalesce(var.token_review_config.auth_path, var.vault_auth_path), ""))) > 0
    error_message = "token_review_config.auth_path MUST NOT be empty."
  }
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "vault_auth_path" {
  description = "Deprecated flat Vault Kubernetes auth mount path superseded by token_review_config.auth_path."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "reviewer_service_account" {
  description = "Deprecated single ServiceAccount superseded by token_review_config.delegator_subjects."
  type = object({
    name      = optional(string, "vault-reviewer")
    namespace = string
  })
  default = null
}
