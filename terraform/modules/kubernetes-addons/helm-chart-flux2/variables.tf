
variable "helm_config" {
  description = "Helm chart parameters. mode selects template (rendered for Talos inlineManifests) or release (installed via helm_release after API convergence). chart_repository is the OCI repository storing the flux2 chart. kubernetes_version is required when mode is template."
  type = object({
    chart_repository   = string
    version            = string
    kubernetes_version = optional(string)
    namespace          = optional(string, "flux-system")
    mode               = optional(string, "template")
    wait               = optional(bool, true)
    timeout            = optional(number, 300)
  })

  validation {
    condition     = contains(["template", "release"], var.helm_config.mode)
    error_message = "helm_config.mode MUST be \"template\" or \"release\"."
  }

  validation {
    condition     = var.helm_config.mode != "template" || try(trimspace(var.helm_config.kubernetes_version), "") != ""
    error_message = "helm_config.kubernetes_version MUST be set when helm_config.mode is \"template\"."
  }

  validation {
    condition = try(
      tonumber(regex("^v?([0-9]+)\\.([0-9]+)\\.[0-9]+", var.helm_config.version)[0]) > 2 ||
      (
        tonumber(regex("^v?([0-9]+)\\.([0-9]+)\\.[0-9]+", var.helm_config.version)[0]) == 2 &&
        tonumber(regex("^v?([0-9]+)\\.([0-9]+)\\.[0-9]+", var.helm_config.version)[1]) >= 20
      ),
      false,
    )
    error_message = "helm_config.version MUST be >= 2.20.0 (Flux appVersion >= 2.10.0, Go 1.27) to support ML-DSA-87 TLS verification."
  }
}

variable "flux_config" {
  description = "Flux controller selection and runtime settings. Optional image and notification controllers default to disabled to minimize cluster memory footprint."
  type = object({
    watch_all_namespaces = optional(bool, true)
    log_level            = optional(string, "info")
    cluster_domain       = optional(string, "cluster.local")
    network_policies     = optional(bool, true)
    multitenancy = optional(object({
      enabled                 = optional(bool, false)
      default_service_account = optional(string, "default")
      privileged              = optional(bool, true)
    }), {})
    controllers = optional(object({
      source           = optional(bool, true)
      kustomize        = optional(bool, true)
      helm             = optional(bool, true)
      notification     = optional(bool, false)
      image_reflector  = optional(bool, false)
      image_automation = optional(bool, false)
    }), {})
  })
  default = {}

  validation {
    condition     = contains(["debug", "info", "error"], var.flux_config.log_level)
    error_message = "flux_config.log_level MUST be \"debug\", \"info\", or \"error\"."
  }

  validation {
    condition     = var.flux_config.controllers.source || var.flux_config.controllers.kustomize || var.flux_config.controllers.helm
    error_message = "At least one core controller (source, kustomize, or helm) MUST be enabled."
  }
}
