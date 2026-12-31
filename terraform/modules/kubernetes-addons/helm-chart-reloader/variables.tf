
variable "helm_config" {
  description = "Helm repository, chart version, and namespace parameters for the Reloader release."
  type = object({
    chart_repository = string
    version          = optional(string, "2.2.11")
    namespace        = optional(string, "reloader")
    create_namespace = optional(bool, true)
    timeout          = optional(number, 300)
  })
}

variable "reloader_config" {
  description = "Runtime configuration flags for the Reloader controller."
  type = object({
    enabled        = optional(bool, true)
    watch_globally = optional(bool, true)
    log_level      = optional(string, "info")
    rbac_enabled   = optional(bool, true)
  })
  default = {}
}
