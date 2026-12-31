
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "keycloak_bootstrap_users" {
  description = "Keycloak bootstrap usernames (human-managed)."
  type = object({
    admin_user = string
    db_user    = string
  })
  sensitive = true
}

variable "keycloak_oidc_user_ids" {
  description = "Employee identifiers receiving Terraform-generated initial Keycloak passwords in Downstream Vault."
  type        = list(string)
  default     = []
}
