
# Virtual Machine Configuration specifications and credentials for the VMs.
variable "guest_config" {
  description = "All configurations related to the virtual machines being provisioned."
  type = object({
    all_nodes_map = map(object({
      ip                   = string
      vcpu                 = number
      ram_size             = number
      os_disk_capacity_gib = optional(number, 40) # Typically `vda.vda2`
      base_image_path      = string
      network_tier         = string
      cpu_mode             = optional(string, null)

      attached_volumes = optional(list(object({
        pool           = string
        volume         = string
        device_name    = optional(string)
        os_disk_format = optional(string, "qcow2")
      })), [])

      # Pre-existing libvirt networks keyed by network name with guest static CIDR values.
      extra_networks = optional(map(string), {})
    }))
  })
}

variable "domain_config" {
  description = "Domain provisioning switches and OS disk image format for linux-generic-domain."
  type = object({
    create_networks = optional(bool)
    start_domains   = optional(bool)
    os_disk_format  = optional(string)
  })
  default = {}

  validation {
    condition     = contains(["raw", "qcow2"], coalesce(var.domain_config.os_disk_format, var.os_disk_format, "qcow2"))
    error_message = "domain_config.os_disk_format must be 'raw' or 'qcow2'."
  }
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "create_networks" {
  description = "Deprecated flat network creation flag superseded by domain_config.create_networks."
  type        = bool
  default     = null
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "start_domains" {
  description = "Deprecated flat domain startup flag superseded by domain_config.start_domains."
  type        = bool
  default     = null
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "os_disk_format" {
  description = "Deprecated flat OS disk format superseded by domain_config.os_disk_format."
  type        = string
  default     = null
}

variable "credentials" {
  description = "Access credentials for the virtual machines."
  type = object({
    username            = string
    ssh_public_key_path = string
  })
}

variable "static_routes" {
  description = "Static routes keyed by network_tier. Each entry is the list of routes for nodes in that tier."
  type = map(list(object({
    to     = string
    via    = string
    metric = number
  })))
  default = {}
}

variable "libvirt_infrastructure" {
  description = "All configurations for Libvirt-managed networks and storage."
  type = map(object({
    network = object({
      nat = object({
        name_network = string
        name_bridge  = string
        mode         = string
        ips = object({
          address = string
          prefix  = number
          dhcp = optional(object({
            start = optional(string)
            end   = optional(string)
          }))
        })
        mtu = number
      })
      hostonly = object({
        name_network = string
        name_bridge  = string
        mode         = string
        ips = object({
          address = string
          prefix  = number
          dhcp = optional(object({
            start = optional(string)
            end   = optional(string)
          }))
        })
        mtu = number
      })
    })
    storage_pool_name = string
  }))
}
