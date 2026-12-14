
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "image_config" {
  description = "Guest VM OS and Packer image coordinates for the HAProxy tier."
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
  description = "Compute and catalog topology per role for the HAProxy tier. extra_networks is computed by this layer, not set by the caller."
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
    })), {})
  }))
}

variable "observability_config" {
  description = "Observability scraper segments, which read /metrics of the stats listener without the stats login. An empty list keeps the login on every path."
  type = object({
    scraper_cidrs = optional(list(string), [])
  })
  default = {}

  validation {
    condition     = alltrue([for cidr in var.observability_config.scraper_cidrs : can(cidrnetmask(cidr))])
    error_message = "observability_config.scraper_cidrs MUST contain IPv4 CIDR blocks."
  }
}
