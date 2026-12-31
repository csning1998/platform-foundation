variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "oauth2_proxy_config" {
  description = "Chart repository and version settings for the Hubble UI oauth2-proxy Helm release."
  type = object({
    chart_repository = optional(string, "https://oauth2-proxy.github.io/manifests")
    chart_version    = optional(string, "10.7.1")
    namespace        = optional(string, "platform-hubble")
  })
  default = {}
}
