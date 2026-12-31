
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "chart_versions" {
  description = "Helm chart versions for the SPIRE child stack."
  type = object({
    spire_nested           = string
    local_path_provisioner = string
  })
}

variable "spire_child_ca_config" {
  description = "Subject settings for the child SPIRE server intermediate CA certificate."
  type = object({
    subject_country = string
  })
}
