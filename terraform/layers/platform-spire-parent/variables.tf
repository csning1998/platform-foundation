
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "spire_trust_domain_reinitialization" {
  description = "Deletes the SPIRE Server datastore and CA keys on the next apply, forcing a fresh trust domain. Never true by default: a routine OS-disk rebuild MUST preserve the existing trust chain. Set true only for a deliberate greenfield reset, then revert to false before the next apply."
  type        = bool
  default     = false
}

variable "image_config" {
  description = "Guest VM OS and Packer image coordinates for SPIRE Server (Parent) service."
  type = object({
    distro          = string
    version         = string
    service         = string
    service_version = optional(string, null)
    path_override   = optional(string, null)
  })

  validation {
    condition     = contains(["ubuntu", "fedora", "rhel"], var.image_config.distro)
    error_message = "image_config.distro must be one of: ubuntu, fedora, rhel."
  }

  validation {
    condition     = can(regex("^[0-9]+(\\.[0-9]+)?$", var.image_config.version))
    error_message = "image_config.version must match a numeric release such as 26.04 or 44."
  }
}

variable "service_config" {
  description = "Compute and catalog topology per role for SPIRE Server (Parent) service."
  type = map(object({
    catalog = object({
      service   = string
      component = string
    })
    primary      = optional(bool, false)
    role         = optional(string, null)
    network_tier = optional(string, "default")
    nodes = optional(map(object({
      ip_suffix            = number
      vcpu                 = number
      ram_size             = number
      os_disk_capacity_gib = optional(number)
      extra_networks       = optional(map(string), {})
    })), {})
  }))
}

variable "observability_config" {
  description = "Observability scraper segments allowed to reach SPIRE Parent Prometheus telemetry (ADR-172). An empty list keeps telemetry disabled."
  type = object({
    scraper_cidrs = optional(list(string), [])
  })
  default = {}

  validation {
    condition     = alltrue([for cidr in var.observability_config.scraper_cidrs : can(cidrnetmask(cidr))])
    error_message = "observability_config.scraper_cidrs MUST contain IPv4 CIDR blocks."
  }
}
