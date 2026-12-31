
variable "cluster_identity" {
  description = "The SSoT identity object of the cluster."
  type = object({
    cluster_name      = string
    node_name_prefix  = string
    storage_pool_name = string
  })
}

variable "cluster_network_map" {
  description = "Pure MECE mapping of calculated network attributes (from foundation-libvirt-resources), keyed by cluster_name. The map MUST contain the entry of this cluster and the entry of every service segment."
  type = map(object({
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
  }))
}

variable "bootstrap_config" {
  description = "Talos Metal ISO path, inline bootstrap manifests (requiring cilium unless skip_kubernetes_checks is true), and hostonly-routed platform CIDRs."
  type = object({
    iso_path             = string
    inline_manifests     = optional(map(string), {})
    platform_route_cidrs = optional(list(string), ["172.16.0.0/16"])
  })
  default = null

  validation {
    condition     = var.bootstrap_config != null || var.talos_iso_path != null
    error_message = "Either bootstrap_config or deprecated talos_iso_path must be set."
  }

  validation {
    condition = (
      var.talos_config.skip_kubernetes_checks ||
      contains(keys(var.bootstrap_config != null ? var.bootstrap_config.inline_manifests : (var.inline_manifests != null ? var.inline_manifests : {})), "cilium")
    )
    error_message = "bootstrap_config.inline_manifests must contain the cilium entry unless talos_config.skip_kubernetes_checks is true."
  }

  validation {
    condition     = alltrue([for cidr in(var.bootstrap_config != null ? var.bootstrap_config.platform_route_cidrs : (var.platform_route_cidrs != null ? var.platform_route_cidrs : ["172.16.0.0/16"])) : can(cidrnetmask(cidr))])
    error_message = "Every bootstrap_config.platform_route_cidrs entry must be an IPv4 CIDR."
  }
}

# Deprecated Expand-Contract shims kept until Wave 4 layers migrate to bootstrap_config.
variable "talos_iso_path" {
  description = "Deprecated Expand-Contract shim for bootstrap_config.iso_path."
  type        = string
  default     = null
}

variable "inline_manifests" {
  description = "Deprecated Expand-Contract shim for bootstrap_config.inline_manifests."
  type        = map(string)
  default     = null
}

variable "platform_route_cidrs" {
  description = "Deprecated Expand-Contract shim for bootstrap_config.platform_route_cidrs."
  type        = list(string)
  default     = null
}

variable "network_infrastructure_map" {
  description = "Physical NAT and HostOnly network config for the cluster's own segment, keyed by cluster_name."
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

variable "network_service_segments" {
  description = "Service segments which the nodes join. Every node takes the host address at its ip_suffix in each segment."
  type = list(object({
    name        = string
    bridge_name = string
    tags        = optional(list(string))
    cidr        = string
  }))
  default = []
}

variable "storage_infrastructure_map" {
  description = "Volumes of the foundation storage map, keyed by volume key. A volume named <node prefix>-<ip suffix>-<name> attaches to the matching node."
  type = map(object({
    pool_name      = string
    volume_name    = string
    os_disk_format = string
  }))
  default = {}
}


variable "node_config" {
  description = "Hardware resources and IP offsets of the control plane nodes, keyed by short keys such as 00. The module names each node <node prefix>-NN in sorted key order. cpu_pin lists one host CPU per vCPU, and null leaves vCPU placement to the host scheduler."
  type = map(object({
    ip_suffix      = number
    vcpu           = number
    ram            = number
    cpu_pin        = optional(list(number))
    extra_networks = optional(map(string), {})
  }))

  validation {
    condition     = alltrue([for key, node in var.node_config : node.cpu_pin == null || length(node.cpu_pin) == node.vcpu])
    error_message = "node_config.cpu_pin MUST list exactly one host CPU per vCPU."
  }

  validation {
    condition     = length(var.node_config) > 0 && length(var.node_config) <= 3
    error_message = "The cluster requires between 1 and 3 Talos control-plane nodes."
  }

  validation {
    condition     = alltrue([for key, node in var.node_config : node.vcpu >= 2 && node.ram >= 2048])
    error_message = "Talos control-plane nodes require at least 2 vCPUs and 2048 MiB RAM."
  }
}

variable "talos_config" {
  description = "Talos settings. The talos_version drives the config schema and the installer image, and MUST match the release of the boot ISO. The os_disk_format defaults to raw for the write pattern of etcd. Every node is a control plane member, and allow_scheduling_on_control_planes lets the workloads run on the nodes. The bootstrap_timeout absorbs the install-to-disk and reboot cycle, and the health_timeout covers the Cilium image pull on which kubelet readiness depends."
  type = object({
    talos_version                      = string
    kubernetes_version                 = string
    os_disk_format                     = optional(string, "raw")
    allow_scheduling_on_control_planes = optional(bool, true)
    skip_kubernetes_checks             = optional(bool, false)
    bootstrap_timeout                  = optional(string, "10m")
    health_timeout                     = optional(string, "15m")
    secureboot                         = optional(bool, false)
    installer_registry                 = optional(string, "factory.talos.dev")
    installer_schematic_id             = optional(string, "376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba")
  })

  validation {
    condition     = contains(["raw", "qcow2"], var.talos_config.os_disk_format)
    error_message = "talos_config.os_disk_format must be 'raw' or 'qcow2'."
  }
}


variable "apiserver_config" {
  description = "kube-apiserver settings. authentication_config is an AuthenticationConfiguration document in YAML, which the module writes to every node and passes to kube-apiserver. Null keeps the default authentication. Talos applies a change of the document only after a reboot."
  type = object({
    authentication_config = optional(string)
  })
  default = {}
}

variable "volume_config" {
  description = "Talos user volume mounted at /var/mnt/<name>. volume_type disk formats the data disk at device, and volume_type directory keeps the volume as a directory of the system disk, which needs no data disk. Null leaves the data disk unformatted."
  type = object({
    name        = string
    volume_type = optional(string, "disk")
    device      = optional(string, "/dev/vdb")
    encryption = optional(object({
      provider      = optional(string, "luks2")
      lock_to_state = optional(bool, true)
    }))
  })
  default = null

  validation {
    condition     = var.volume_config == null || contains(["disk", "directory"], var.volume_config.volume_type)
    error_message = "volume_config.volume_type MUST be disk or directory."
  }

  validation {
    condition     = var.volume_config == null || var.volume_config.volume_type != "directory" || var.volume_config.encryption == null
    error_message = "volume_config.encryption is unsupported when volume_type is directory."
  }
}

variable "registry_mirror_config" {
  description = "Pull-through cache which every node uses in place of the upstream registries. The host is the registry host name, the CA is the PEM bundle which verifies the registry certificate, and each mirror maps an upstream domain to a project on the host. Null keeps the upstream registries."
  type = object({
    host    = string
    ca_pem  = string
    mirrors = map(string)
  })
  default = null
}
