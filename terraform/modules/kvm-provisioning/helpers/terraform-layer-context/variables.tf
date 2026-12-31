
# SSoT metadata inputs, nested by service name then component name.
variable "global_topology_identity" {
  description = "SSoT topology identity map from foundation-metadata."
  type = map(map(object({
    cluster_name      = string
    stage             = string
    storage_pool_name = string
    bridge_name_host  = string
    bridge_name_nat   = string
    node_name_prefix  = string
    ansible_inventory = string
    ssh_config        = string
    groups = map(object({
      node_name_prefix = string
    }))
  })))
}

variable "global_topology_network" {
  description = "SSoT topology network map from foundation-metadata."
  type = map(map(object({
    segment_key     = string
    cidr_block      = string
    pod_cidr        = optional(string)
    service_cidr    = optional(string)
    egress_cidr     = optional(string)
    nat_gateway     = string
    nat_cidr_block  = string
    nat_cidr_index  = number
    interface_alias = string
    runtime         = string
    mac_address     = string
    node_ips        = list(string)
    vip             = string
    tags            = list(string)
    ip_range = object({
      start_ip = number
      end_ip   = number
    })
    nat_dhcp = object({
      start = string
      end   = string
    })
    ports = map(object({
      frontend_port            = number
      backend_port             = number
      health_check_type        = string
      health_check_http_path   = string
      health_check_http_expect = string
      health_check_ssl         = bool
      health_check_sni         = optional(string)
      health_check_port        = optional(number)
      send_proxy_v2            = bool
    }))
  })))
}

variable "global_pki_map" {
  description = "PKI role map from foundation-metadata."
  type = map(object({
    key         = string
    ttl_stage   = string
    has_ingress = bool
    dns_san     = list(string)
    ou          = list(string)
    auth_config = object({
      method = string
      path   = string
    })
    oidc_client = optional(object({
      name          = string
      redirect_path = string
      client_id     = string
    }), null)
  }))
}

variable "global_network_baseline" {
  description = "Global network baseline parameters (MSS, MTU, Node Exporter port) from foundation-metadata."
  type = object({
    global_mss         = number
    global_mtu         = number
    node_exporter_port = number
  })
}

variable "infrastructure_map" {
  description = "Physical network infrastructure map from platform-cilium-hubble handover."
  type = map(object({
    network = object({
      hostonly = object({
        bridge_name = string
        cidr        = string
        gateway     = string
        mtu         = number
        name        = string
        prefix      = number
      })
      nat = object({
        bridge_name = string
        cidr        = string
        gateway     = string
        mtu         = number
        name        = string
        prefix      = number
        stage       = string
        dhcp = object({
          start = string
          end   = string
        })
      })
    })
    service_vip_config = optional(object({
      vip  = string
      tags = list(string)
      ports = map(object({
        frontend_port            = number
        backend_port             = number
        health_check_type        = string
        health_check_http_path   = string
        health_check_http_expect = string
        health_check_ssl         = bool
        health_check_sni         = optional(string)
        health_check_port        = optional(number)
        send_proxy_v2            = bool
      }))
    }))
    # Transitional Expand-Contract shim; removed after layer callers migrate.
    lb_config = optional(object({
      vip  = string
      tags = list(string)
      ports = map(object({
        frontend_port            = number
        backend_port             = number
        health_check_type        = string
        health_check_http_path   = string
        health_check_http_expect = string
        health_check_ssl         = bool
        health_check_sni         = optional(string)
        health_check_port        = optional(number)
        send_proxy_v2            = bool
      }))
    }))
    backend_servers = list(object({
      ip   = string
      name = string
    }))
    runtime = string
  }))
}

variable "vault_downstream_config" {
  description = "Optional Downstream Vault VIP and security-vault-downstream-pki outputs for Vault Agent integration."
  type = object({
    service_vip = optional(string)
    pki_outputs = optional(object({
      vault_downstream_pki_configuration = object({
        path = string
        leaf_roles = map(object({
          id              = string
          name            = string
          allowed_domains = list(string)
        }))
      })
      vault_bastion_pki_trust_anchors = object({
        path        = string
        content_b64 = string
      })
      vault_downstream_pki_issuer_cert_b64 = string
    }))
  })
  default = {}
}

variable "target_config" {
  description = "Role-to-cluster SSoT mapping and optional explicit primary role override."
  type = object({
    clusters     = optional(map(string))
    primary_role = optional(string)
  })
  default = {}

  validation {
    condition     = length(var.target_config.clusters != null ? var.target_config.clusters : (var.target_clusters != null ? var.target_clusters : {})) > 0
    error_message = "target_config.clusters must contain at least one entry."
  }
}

variable "host_config" {
  description = "Guest VM login usernames keyed by cluster_name and optional Packer output root directory."
  type = object({
    guest_usernames    = optional(map(string))
    packer_output_root = optional(string)
  })
  default = {}
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "vault_downstream_service_vip" {
  description = "Deprecated flat Downstream Vault VIP superseded by vault_downstream_config.service_vip."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "vault_downstream_pki_outputs" {
  description = "Deprecated flat Downstream Vault PKI outputs superseded by vault_downstream_config.pki_outputs."
  type = object({
    vault_downstream_pki_configuration = object({
      path = string
      leaf_roles = map(object({
        id              = string
        name            = string
        allowed_domains = list(string)
      }))
    })
    vault_bastion_pki_trust_anchors = object({
      path        = string
      content_b64 = string
    })
    vault_downstream_pki_issuer_cert_b64 = string
  })
  default = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "target_clusters" {
  description = "Deprecated flat role-to-cluster map superseded by target_config.clusters."
  type        = map(string)
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "primary_role" {
  description = "Deprecated flat primary role key superseded by target_config.primary_role."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "packer_output_root" {
  description = "Deprecated flat Packer output root superseded by host_config.packer_output_root."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "guest_usernames" {
  description = "Deprecated flat guest VM usernames map superseded by host_config.guest_usernames."
  type        = map(string)
  default     = null
}

variable "image_config" {
  description = "Guest VM OS and Packer image coordinates."
  type = object({
    distro          = string
    version         = string
    service         = string
    service_version = optional(string, null)
    path_override   = optional(string, null)
  })
  default = null
}

variable "service_config" {
  description = "Compute topology per role. Keys must match target_clusters keys."
  type = map(object({
    catalog = optional(object({
      service   = string
      component = string
    }), null)
    primary         = optional(bool, false)
    role            = optional(string, null)
    network_tier    = optional(string, "default")
    base_image_path = optional(string, null)
    nodes = optional(map(object({
      ip_suffix            = number
      vcpu                 = number
      ram_size             = number
      os_disk_capacity_gib = optional(number)
      cpu_mode             = optional(string, null)
      attached_volumes = optional(list(object({
        pool   = string
        volume = string
      })), [])

      # Forwarded unchanged to linux-generic-domain as libvirt network name to static guest CIDR.
      extra_networks = optional(map(string), {})
    })), {})
  }))

  validation {
    condition     = var.target_config.primary_role != null || var.primary_role != null || length([for _, cfg in var.service_config : 1 if cfg.primary]) <= 1
    error_message = "At most one role in service_config may set primary = true when target_config.primary_role is unset."
  }
}
