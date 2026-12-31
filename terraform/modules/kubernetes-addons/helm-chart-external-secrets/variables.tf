
variable "helm_config" {
  description = "Helm chart parameters. mode selects template (rendered for Talos inlineManifests) or release (installed via helm_release after API convergence). chart_repository is the OCI repository storing the chart. kubernetes_version is required when mode is template."
  type = object({
    chart_repository   = string
    version            = string
    kubernetes_version = optional(string)
    namespace          = optional(string, "external-secrets")
    mode               = optional(string, "template")
    wait               = optional(bool, true)
    timeout            = optional(number, 600)
  })

  validation {
    condition     = contains(["template", "release"], var.helm_config.mode)
    error_message = "helm_config.mode MUST be \"template\" or \"release\"."
  }

  validation {
    condition     = var.helm_config.mode != "template" || try(trimspace(var.helm_config.kubernetes_version), "") != ""
    error_message = "helm_config.kubernetes_version MUST be set when helm_config.mode is \"template\"."
  }
}
