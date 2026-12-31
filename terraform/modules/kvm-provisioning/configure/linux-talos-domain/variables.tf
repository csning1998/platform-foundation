
variable "domain_config" {
  description = "Network creation flag, Talos Metal ISO path, and OS disk image format."
  type = object({
    create_networks = optional(bool)
    talos_iso_path  = optional(string)
    os_disk_format  = optional(string)
  })
  default = {}

  validation {
    condition     = contains(["raw", "qcow2"], coalesce(var.domain_config.os_disk_format, var.os_disk_format, "raw"))
    error_message = "domain_config.os_disk_format must be 'raw' or 'qcow2'."
  }

  validation {
    condition     = try(coalesce(var.domain_config.talos_iso_path, var.talos_iso_path), "") != ""
    error_message = "domain_config.talos_iso_path must be a non-empty string."
  }
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "create_networks" {
  description = "Deprecated flat network creation flag superseded by domain_config.create_networks."
  type        = bool
  default     = null
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "talos_iso_path" {
  description = "Deprecated flat Talos Metal ISO path superseded by domain_config.talos_iso_path."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "os_disk_format" {
  description = "Deprecated flat OS disk format superseded by domain_config.os_disk_format."
  type        = string
  default     = null
}

variable "talos_cluster_vm_config" {
  description = "Talos node specifications defining hardware resources and ordered interface bindings (NAT, HostOnly, followed by service segments)."
  type = object({
    storage_pool_name = string
    nodes = map(object({
      vcpu                 = number
      ram                  = number
      cpu_pin              = optional(list(number))
      os_disk_capacity_gib = optional(number, 40)

      # Pre-provisioned volumes, which foundation-libvirt-resources creates. The volumes attach after the OS disk in list order.
      attached_volumes = optional(list(object({
        pool           = string
        volume         = string
        os_disk_format = string
      })), [])

      interfaces = list(object({
        network_name = string
        mac          = string
        alias        = optional(string)
        addresses    = optional(list(string), [])
      }))
    }))
  })

  validation {
    condition = alltrue([
      for node in values(var.talos_cluster_vm_config.nodes) :
      length(node.interfaces) >= 2 && length(node.interfaces[1].addresses) >= 1
    ])
    error_message = "Every node requires at least two interfaces, with interfaces[1] (the HostOnly interface) having at least one static address."
  }
}

variable "network_infrastructure" {
  description = "HostOnly and NAT network specifications keyed by cluster_name. NAT includes DHCP allocation for initial maintenance-mode bootstrap."
  type = map(object({
    hostonly = object({
      name        = string
      bridge_name = string
      gateway     = string
      prefix      = number
      mtu         = number
    })
    nat = object({
      name        = string
      bridge_name = string
      gateway     = string
      prefix      = number
      mtu         = number
      dhcp = optional(object({
        start = string
        end   = string
      }))
    })
    access_scope = optional(string)
  }))
}

variable "talos_cluster_service_segments" {
  description = "Service segment network definitions for infrastructure creation, matching the network_service_segments schema consumed by talos-interface-planner."
  type = list(object({
    name        = string
    bridge_name = string
    cidr        = string
    tags        = optional(list(string))
  }))
}

variable "node_trust_config" {
  description = "Optional UEFI SecureBoot, persistent vTPM 2.0, and swtpm encryption secret UUID settings. Note dmacvicar/libvirt 0.9.7 exposes domain uuid as read-only."
  type = object({
    enable_secure_boot = optional(bool, false)
    enable_vtpm        = optional(bool, false)
    swtpm_secret_uuid  = optional(string)
  })
  default = {}
}
