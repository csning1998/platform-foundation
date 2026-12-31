
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "flux_config" {
  description = "Rotation revision counter for the write-only core v1 Harbor OCI pull Secret when Day-0 Flux OCI is enabled on platform-cilium-hubble."
  type = object({
    secret_revision = optional(number, 1)
  })
  default = {}

  validation {
    condition     = var.flux_config.secret_revision >= 1
    error_message = "flux_config.secret_revision MUST be a positive integer."
  }
}
