variable "runtime_config" {
  description = "Runtime classification for the HAProxy tier across the five supported runtimes."
  type = object({
    runtime                    = string
    kubernetes_native_runtimes = list(string)
  })

  validation {
    condition     = contains(["baremetal", "docker", "podman", "microk8s", "kubeadm", "rke2", "minikube", "talos", "external", "ubuntu", "fedora", "rhel"], var.runtime_config.runtime)
    error_message = "runtime_config.runtime must be a valid catalog or OS runtime."
  }
}

variable "segment_config" {
  description = "Catalog infrastructure map and exclusion settings selecting fronted non-Kubernetes segments."
  type = object({
    excluded_cluster_name = string
    extra_ip_offset       = optional(number, 240)
    infrastructure_map = map(object({
      runtime = string
      network = object({
        hostonly = object({
          name    = string
          cidr    = string
          prefix  = number
          gateway = string
        })
      })
      service_vip_config = object({
        vip = optional(string)
        ports = map(object({
          frontend_port            = number
          backend_port             = optional(number)
          protocol                 = optional(string)
          health_check_type        = optional(string)
          health_check_port        = optional(number)
          health_check_ssl         = optional(bool)
          health_check_sni         = optional(string)
          health_check_http_path   = optional(string)
          health_check_http_expect = optional(string)
          send_proxy_v2            = optional(bool)
        }))
      })
      backend_servers = list(object({
        name = string
        ip   = string
      }))
    }))
  })

  validation {
    condition     = var.segment_config.extra_ip_offset >= 1 && var.segment_config.extra_ip_offset <= 254
    error_message = "segment_config.extra_ip_offset must be within [1, 254]."
  }

  validation {
    condition = alltrue([
      for _, seg in var.segment_config.infrastructure_map : can(cidrnetmask(seg.network.hostonly.cidr))
    ])
    error_message = "All infrastructure_map hostonly CIDRs must be valid IPv4 CIDRs."
  }

  validation {
    condition = alltrue([
      for key, seg in var.segment_config.infrastructure_map :
      (
        key == var.segment_config.excluded_cluster_name ||
        contains(var.runtime_config.kubernetes_native_runtimes, seg.runtime) ||
        seg.service_vip_config.vip == null ||
        length(seg.backend_servers) == 0 ||
        (
          tonumber(split(".", seg.network.hostonly.cidr)[2]) >= 1 &&
          tonumber(split(".", seg.network.hostonly.cidr)[2]) <= 255
        )
      )
    ])
    error_message = "Every fronted segment's derived VRID must fall within the valid VRRP range [1, 255]."
  }

  validation {
    condition = length([
      for key, seg in var.segment_config.infrastructure_map :
      tonumber(split(".", seg.network.hostonly.cidr)[2])
      if key != var.segment_config.excluded_cluster_name
      && !contains(var.runtime_config.kubernetes_native_runtimes, seg.runtime)
      && seg.service_vip_config.vip != null
      && length(seg.backend_servers) > 0
      ]) == length(distinct([
        for key, seg in var.segment_config.infrastructure_map :
        tonumber(split(".", seg.network.hostonly.cidr)[2])
        if key != var.segment_config.excluded_cluster_name
        && !contains(var.runtime_config.kubernetes_native_runtimes, seg.runtime)
        && seg.service_vip_config.vip != null
        && length(seg.backend_servers) > 0
    ]))
    error_message = "Two fronted segments derived the same VRID; VRRP requires a unique virtual_router_id per L2 segment."
  }

  validation {
    condition = alltrue(flatten([
      for key, seg in var.segment_config.infrastructure_map : [
        for idx in range(length(var.node_config.node_keys)) : (
          var.segment_config.extra_ip_offset + idx < pow(2, 32 - seg.network.hostonly.prefix) - 1 &&
          !contains(
            concat(
              [for server in seg.backend_servers : server.ip],
              [seg.service_vip_config.vip, seg.network.hostonly.gateway]
            ),
            cidrhost(seg.network.hostonly.cidr, var.segment_config.extra_ip_offset + idx)
          )
        )
      ]
      if key != var.segment_config.excluded_cluster_name
      && !contains(var.runtime_config.kubernetes_native_runtimes, seg.runtime)
      && seg.service_vip_config.vip != null
      && length(seg.backend_servers) > 0
    ]))
    error_message = "extra_ip_offset collides with a fronted segment's gateway, backend IP, VIP, or broadcast bounds."
  }
}

variable "node_config" {
  description = "HAProxy node keys used to derive deterministic per-node extra_networks addresses."
  type = object({
    node_keys = list(string)
  })
}

variable "haproxy_config" {
  description = "HAProxy role inputs assembled into extra_vars matching platform_haproxy meta/argument_specs.yml."
  type = object({
    cluster_name         = string
    owner_code           = string
    credential_kv_path   = string
    listen_ip            = string
    stats_port           = number
    ca_bundle_b64        = string
    pki_mount            = string
    pki_role             = string
    common_name          = string
    alt_names            = optional(string, "")
    ip_sans              = optional(string, "")
    metrics_source_cidrs = optional(list(string), [])
    global_mss           = number
    access_scope         = string
  })
}
