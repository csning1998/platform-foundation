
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
    storage_pool_name     = string
    service_segment_names = optional(list(string), [])
  })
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
