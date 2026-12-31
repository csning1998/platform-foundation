variable "gitlab_terraform_state_base" {
  description = "GitLab Terraform state API URL hosting every state in this repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "operator_chart_versions" {
  description = "Helm chart versions and wait timeout for Harbor Upstream operator controllers."
  type = object({
    cert_manager     = string
    external_secrets = string
    timeout          = optional(number, 600)
  })
}
