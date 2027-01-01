
variable "gitlab_terraform_state_base" {
  description = "GitLab Terraform state API URL hosting every state in this repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "harbor_addon_config" {
  description = "Helm chart coordinates, storage path, and namespace settings for Harbor Upstream on Kubernetes runtimes."
  type = object({
    namespace                            = optional(string, "harbor")
    local_path_provisioner_repository    = optional(string, "oci://ghcr.io/rancher/local-path-provisioner/charts")
    local_path_provisioner_chart_version = string
    local_path_node_path                 = optional(string, "/data/harbor")
    harbor_repository                    = optional(string, "https://helm.goharbor.io")
    harbor_chart_version                 = string
    notary_prefix                        = optional(string, "notary")
    enable_trivy                         = optional(bool, true)
    timeout                              = optional(number, 600)
  })
}
