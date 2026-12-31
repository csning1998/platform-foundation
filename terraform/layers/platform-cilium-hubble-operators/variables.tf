variable "gitlab_terraform_state_base" {
  description = "GitLab Terraform state API URL hosting every state in this repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "operator_chart_versions" {
  description = "Helm chart versions and wait timeout for Cilium Hubble operator and Flux2 controllers."
  type = object({
    cert_manager     = string
    external_secrets = string
    flux2            = string
    timeout          = optional(number, 600)
  })
}

variable "flux_config" {
  description = "Optional Day-0 Flux OCI bootstrap metadata exported for provision-cilium-hubble reconciliation."
  type = object({
    enabled          = bool
    repository_name  = optional(string, "cilium-hubble-manifests")
    artifact_tag     = optional(string, "v1")
    auth_secret_name = optional(string, "harbor-upstream-oci-auth")
    interval         = optional(string, "5m")
  })
  default = null
}
