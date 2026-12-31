
variable "foundation_identity" {
  description = "Owner code and repository name identifying this repository's catalog entries, cluster names, Vault KV paths, and GitLab project."
  type = object({
    owner_code      = string
    repository_name = string
  })

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.foundation_identity.owner_code))
    error_message = "owner_code must only contain lowercase letters, numbers, and single hyphens between words."
  }

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.foundation_identity.repository_name))
    error_message = "repository_name must only contain lowercase letters, numbers, and single hyphens between words."
  }
}

variable "external_owner_quotas" {
  description = "Reserved service names and cidr_index ranges delegated to external owner repositories."
  type = map(object({
    services = list(string)
    cidr_index = object({
      first = number
      last  = number
    })
  }))

  validation {
    condition = alltrue([
      for owner in keys(var.external_owner_quotas) : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", owner))
    ])
    error_message = "External owner keys must only contain lowercase letters, numbers, and single hyphens between words."
  }

  validation {
    condition = alltrue([
      for quota in var.external_owner_quotas : (
        quota.cidr_index.first >= 1 &&
        quota.cidr_index.last <= 254 &&
        quota.cidr_index.first <= quota.cidr_index.last
      )
    ])
    error_message = "Each external owner cidr_index range must satisfy 1 <= first <= last <= 254."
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
