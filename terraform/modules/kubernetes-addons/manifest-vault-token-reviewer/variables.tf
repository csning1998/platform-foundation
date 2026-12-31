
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
    auth_path = string
    delegator_subjects = optional(list(object({
      name      = string
      namespace = string
    })), [])
  })

  validation {
    condition     = length(trimspace(var.token_review_config.auth_path)) > 0
    error_message = "token_review_config.auth_path MUST NOT be empty."
  }
}
