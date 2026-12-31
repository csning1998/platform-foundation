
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
    create_networks = optional(bool, true)
    start_domains   = optional(bool, true)
    os_disk_format  = optional(string, "qcow2")
  })
  default = {}

  validation {
    condition     = contains(["raw", "qcow2"], var.domain_config.os_disk_format)
    error_message = "domain_config.os_disk_format must be 'raw' or 'qcow2'."
  }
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
