
variable "node_config" {
  description = "Talos node specifications keyed by node key, with optional extra static CIDR network mappings."
  type = map(object({
    ip_suffix            = number
    vcpu                 = number
    ram                  = number
    os_disk_capacity_gib = optional(number, 40)
    extra_networks       = optional(map(string), {})
  }))

  validation {
    condition     = length(var.node_config) > 0
    error_message = "At least one node must be defined."
  }
}

variable "planner_config" {
  description = "Storage pool name and ordered service segment names attached as additional node interfaces."
  type = object({
    storage_pool_name     = optional(string)
    service_segment_names = optional(list(string))
  })
  default = {}

  validation {
    condition     = try(coalesce(var.planner_config.storage_pool_name, var.storage_pool_name), "") != ""
    error_message = "planner_config.storage_pool_name must be a non-empty string."
  }
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "storage_pool_name" {
  description = "Deprecated flat storage pool name superseded by planner_config.storage_pool_name."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after orchestrate callers migrate.
variable "service_segment_names" {
  description = "Deprecated flat service segment names superseded by planner_config.service_segment_names."
  type        = list(string)
  default     = null
}

variable "cluster_network" {
  description = "Network attributes of the own segment of the cluster from SSoT (mac_address, cidr_block)."
  type = object({
    mac_address = string
    cidr_block  = string
  })
}

variable "network_infra" {
  description = "Physical NAT and HostOnly network config for the own segment of the cluster."
  type = object({
    nat = object({
      name        = string
      bridge_name = string
      gateway     = string
      prefix      = number
      dhcp = optional(object({
        start = string
        end   = string
      }))
      mtu = number
    })
    hostonly = object({
      name        = string
      bridge_name = string
      gateway     = string
      prefix      = number
      mtu         = number
    })
    access_scope = optional(string)
  })
}

variable "cluster_network_map" {
  description = "Topology network map keyed by cluster_name for service segment MAC, alias, and CIDR resolution."
  type = map(object({
    interface_alias = string
    mac_address     = string
    cidr_block      = string
  }))
}
