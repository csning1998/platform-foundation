
variable "helm_config" {
  description = "Helm chart coordinates and release lifecycle settings. Supports oci:// proxy repositories and https:// upstream repositories."
  type = object({
    release_name     = optional(string, "harbor")
    chart_repository = string
    version          = string
    namespace        = string
    timeout          = number
    create_namespace = optional(bool, true)
  })
}

variable "harbor_config" {
  description = "Harbor application identity, credentials, and feature flags."
  type = object({
    hostname                       = string
    external_url                   = optional(string)
    notary_prefix                  = string
    admin_password                 = optional(string)
    secret_key                     = optional(string)
    existing_secret_admin_password = optional(string)
    existing_secret_secret_key     = optional(string)
    dns_sans                       = list(string)
    enable_trivy                   = optional(bool, false)
  })
  sensitive = true

  validation {
    condition = (
      (var.harbor_config.existing_secret_admin_password != null && trimspace(var.harbor_config.existing_secret_admin_password) != "") ||
      (var.harbor_config.admin_password != null && trimspace(var.harbor_config.admin_password) != "")
    )
    error_message = "Either harbor_config.existing_secret_admin_password or harbor_config.admin_password must be set."
  }

  validation {
    condition = (
      (var.harbor_config.existing_secret_secret_key != null && trimspace(var.harbor_config.existing_secret_secret_key) != "") ||
      (var.harbor_config.secret_key != null && trimspace(var.harbor_config.secret_key) != "")
    )
    error_message = "Either harbor_config.existing_secret_secret_key or harbor_config.secret_key must be set."
  }
}

variable "expose_config" {
  description = "Service exposure, TLS, and optional Ingress/cert-manager settings."
  type = object({
    type            = optional(string, "ingress")
    tls_enabled     = optional(bool, true)
    tls_secret_name = optional(string)
    node_port_http  = optional(number)
    ingress = optional(object({
      class_name        = string
      issuer_name       = string
      issuer_kind       = string
      cert_duration     = string
      cert_renew_before = string
    }))
  })

  validation {
    condition     = contains(["ingress", "nodePort", "clusterIP"], var.expose_config.type)
    error_message = "expose_config.type must be one of ingress, nodePort, or clusterIP."
  }

  validation {
    condition     = var.expose_config.type != "ingress" || var.expose_config.ingress != null
    error_message = "expose_config.ingress is required when expose_config.type is ingress."
  }

  validation {
    condition     = !var.expose_config.tls_enabled || (var.expose_config.tls_secret_name != null && trimspace(var.expose_config.tls_secret_name) != "")
    error_message = "expose_config.tls_secret_name is required when expose_config.tls_enabled is true."
  }
}

variable "persistence_config" {
  description = "Local persistence configuration used when external_services.s3 is null."
  type = object({
    enabled = optional(bool, false)
  })
  default = {}
}

variable "external_services" {
  description = "Optional external Postgres, Redis, and S3 backends. Null entries fall back to Harbor bundled internal components."
  type = object({
    postgres = optional(object({
      host     = string
      port     = string
      password = string
    }))
    redis = optional(object({
      host     = string
      password = string
    }))
    s3 = optional(object({
      bucket     = string
      region     = string
      access_key = string
      secret_key = string
      endpoint   = string
    }))
  })
  default   = {}
  sensitive = true
}

variable "ca_bundle" {
  description = "Optional custom CA bundle mounted into Harbor components."
  type = object({
    name        = string
    content     = string
    secret_name = string
  })
  default = null
}

# Upstream Harbor Helm chart values schema is arbitrary and passed straight to yamlencode.
variable "helm_values_override" {
  description = "Extra Helm values merged after module-generated defaults."
  type        = any
  default     = {}
}
