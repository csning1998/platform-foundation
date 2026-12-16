
variable "domain_suffix" {
  description = "Root domain across all consumer projects, used to derive DNS SANs."
  type        = string
}

variable "network_baseline" {
  description = "Base network configuration including CIDR, VIP offsets, and MAC prefixes."
  type = object({
    cidr_block         = string
    host_vip_offset    = number
    global_mac_prefix  = string
    global_mtu         = number
    global_mss         = number
    node_exporter_port = number
    cidr_subnet_bits   = optional(number, 8)
    cidr_nat_offset    = optional(number, 124)
    cidr_index_max     = optional(number, 248)
  })

  validation {
    condition     = can(cidrnetmask(var.network_baseline.cidr_block))
    error_message = "The 'cidr_block' must be a valid IPv4 CIDR range (e.g., 172.16.0.0/16)."
  }

  validation {
    condition     = can(regex("^([0-9a-fA-F]{2}:){2}[0-9a-fA-F]{2}$", var.network_baseline.global_mac_prefix))
    error_message = "The 'global_mac_prefix' must be in the format XX:XX:XX (e.g., 52:54:00)."
  }

  validation {
    condition     = var.network_baseline.host_vip_offset < 255
    error_message = "host_vip_offset must be less than 255 to fit within a /24 subnet."
  }

  # Constrains NAT and HostOnly ranges to prevent address space collisions and cidrsubnet netnum overflow.
  validation {
    condition = (
      var.network_baseline.cidr_nat_offset >= 1 &&
      var.network_baseline.cidr_index_max > var.network_baseline.cidr_nat_offset &&
      var.network_baseline.cidr_index_max <= 2 * var.network_baseline.cidr_nat_offset &&
      var.network_baseline.cidr_index_max < pow(2, var.network_baseline.cidr_subnet_bits)
    )
    error_message = "cidr_nat_offset must be >= 1; cidr_index_max must be greater than cidr_nat_offset, no greater than 2 * cidr_nat_offset so the paired NAT range does not overlap the HostOnly range, and strictly less than 2^cidr_subnet_bits so cidrsubnet() never receives an out-of-range netnum."
  }
}

variable "service_catalog" {
  description = "The Single Source of Truth (SSoT) for all services, component, ingress, and dependencies, passed through to the service_catalog module for validation."
  type = map(object({
    owner = string
    stage = string

    components = map(object({
      provider       = string
      runtime        = string
      cidr_index     = number
      os_disk_format = string
      tags           = optional(list(string), [])
      node_groups    = optional(list(string), [])
      ip_range = object({
        start_ip = number
        end_ip   = number
      })
      ports = optional(map(object({
        frontend_port            = number
        backend_port             = number
        health_check_type        = optional(string, "tcp")
        health_check_http_path   = optional(string, "/")
        health_check_http_expect = optional(string, "status 200")
        health_check_ssl         = optional(bool, false)
        health_check_sni         = optional(string)
        health_check_port        = optional(number)
        send_proxy_v2            = optional(bool, false)
      })), {})
      data_disks = optional(list(object({
        name_suffix  = string
        capacity_gib = optional(number, 20)
      })), [])
      ingress = optional(map(object({
        subdomains  = list(string)
        node_groups = optional(list(string), [])
        target      = optional(string, "vip")
        ip_offset   = optional(number, null)
        node_index  = optional(number, 0)
      })), {})
      oidc_client = optional(object({
        name          = string
        redirect_path = string
      }), null)
      ssh = optional(object({
        enabled                  = optional(bool, false)
        username                 = optional(string, "operator")
        identity_algorithm       = optional(string, "ed25519")
        strict_host_key_checking = optional(bool, true)
        password_authentication  = optional(bool, false)
      }), {})
    }))
  }))
}

variable "project_code" {
  description = "Owner code of every catalog entry of this repository. The value prefixes the cluster names, the Vault KV paths, and the identity strings."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.project_code))
    error_message = "project_code must only contain lowercase letters, numbers, and single hyphens between words."
  }
}
