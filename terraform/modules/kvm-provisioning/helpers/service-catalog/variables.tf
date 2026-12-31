
variable "domain_suffix" {
  description = "Root domain across all services, used to derive DNS SANs."
  type        = string
}

variable "network_baseline" {
  description = "Base network configuration including CIDR, VIP offsets, and MAC prefixes."
  type = object({
    cidr_block           = string
    pod_network_cidr     = optional(string, "10.0.0.0/9")
    service_network_cidr = optional(string, "10.128.0.0/12")
    host_vip_offset      = number
    global_mac_prefix    = string
    global_mtu           = number
    global_mss           = number
    node_exporter_port   = number
    cidr_subnet_bits     = optional(number, 8)
    cidr_nat_offset      = optional(number, 124)
    cidr_index_max       = optional(number, 248)
  })

  # Validate CIDR Block Format
  validation {
    condition     = can(cidrnetmask(var.network_baseline.cidr_block))
    error_message = "The 'cidr_block' must be a valid IPv4 CIDR range (e.g., 172.16.0.0/16)."
  }

  # Validate MAC Prefix Format. Should be in the format XX:XX:XX (e.g., 52:54:00)
  validation {
    condition     = can(regex("^([0-9a-fA-F]{2}:){2}[0-9a-fA-F]{2}$", var.network_baseline.global_mac_prefix))
    error_message = "The 'global_mac_prefix' must be in the format XX:XX:XX (e.g., 52:54:00)."
  }

  # Validate VIP Offset Range
  validation {
    condition     = var.network_baseline.host_vip_offset < 255
    error_message = "host_vip_offset must be less than 255 to fit within a /24 subnet."
  }

  # Validate that cidr_nat_offset and cidr_index_max leave a non-empty, non-overlapping range
  validation {
    condition = (
      var.network_baseline.cidr_nat_offset >= 1 &&
      var.network_baseline.cidr_index_max > var.network_baseline.cidr_nat_offset &&
      var.network_baseline.cidr_index_max <= 2 * var.network_baseline.cidr_nat_offset &&
      var.network_baseline.cidr_index_max < pow(2, var.network_baseline.cidr_subnet_bits)
    )
    error_message = "cidr_nat_offset must be >= 1; cidr_index_max must be greater than cidr_nat_offset, no greater than 2 * cidr_nat_offset so the paired NAT range does not overlap the HostOnly range, and strictly less than 2^cidr_subnet_bits so cidrsubnet() never receives an out-of-range netnum."
  }

  # Validate Pod and Service network pool CIDR syntax
  validation {
    condition = (
      can(cidrnetmask(var.network_baseline.pod_network_cidr)) &&
      can(cidrnetmask(var.network_baseline.service_network_cidr))
    )
    error_message = "Both pod_network_cidr and service_network_cidr must be valid IPv4 CIDRs."
  }

  # Validate CIDR pool prefix lengths fit cidr_subnet_bits within IPv4 /32
  validation {
    condition = (
      !can(cidrnetmask(var.network_baseline.cidr_block)) ||
      !can(cidrnetmask(var.network_baseline.pod_network_cidr)) ||
      !can(cidrnetmask(var.network_baseline.service_network_cidr)) ||
      (
        tonumber(split("/", var.network_baseline.cidr_block)[1]) + var.network_baseline.cidr_subnet_bits <= 32 &&
        tonumber(split("/", var.network_baseline.pod_network_cidr)[1]) + var.network_baseline.cidr_subnet_bits <= 32 &&
        tonumber(split("/", var.network_baseline.service_network_cidr)[1]) + var.network_baseline.cidr_subnet_bits <= 32
      )
    )
    error_message = "cidr_block, pod_network_cidr, and service_network_cidr prefix lengths plus cidr_subnet_bits must not exceed 32."
  }

  # Validate Host, Pod, and Service CIDR pools are pairwise disjoint
  validation {
    condition = (
      !can(cidrnetmask(var.network_baseline.cidr_block)) ||
      !can(cidrnetmask(var.network_baseline.pod_network_cidr)) ||
      !can(cidrnetmask(var.network_baseline.service_network_cidr)) ||
      (
        cidrhost("${cidrhost(var.network_baseline.pod_network_cidr, 0)}/${split("/", var.network_baseline.cidr_block)[1]}", 0) != cidrhost(var.network_baseline.cidr_block, 0) &&
        cidrhost("${cidrhost(var.network_baseline.cidr_block, 0)}/${split("/", var.network_baseline.pod_network_cidr)[1]}", 0) != cidrhost(var.network_baseline.pod_network_cidr, 0) &&
        cidrhost("${cidrhost(var.network_baseline.service_network_cidr, 0)}/${split("/", var.network_baseline.cidr_block)[1]}", 0) != cidrhost(var.network_baseline.cidr_block, 0) &&
        cidrhost("${cidrhost(var.network_baseline.cidr_block, 0)}/${split("/", var.network_baseline.service_network_cidr)[1]}", 0) != cidrhost(var.network_baseline.service_network_cidr, 0) &&
        cidrhost("${cidrhost(var.network_baseline.service_network_cidr, 0)}/${split("/", var.network_baseline.pod_network_cidr)[1]}", 0) != cidrhost(var.network_baseline.pod_network_cidr, 0) &&
        cidrhost("${cidrhost(var.network_baseline.pod_network_cidr, 0)}/${split("/", var.network_baseline.service_network_cidr)[1]}", 0) != cidrhost(var.network_baseline.service_network_cidr, 0)
      )
    )
    error_message = "cidr_block, pod_network_cidr, and service_network_cidr must not overlap."
  }
}

variable "service_catalog" {
  description = "The Single Source of Truth (SSoT) for all services, component, ingress, and dependencies, owned by the calling project."
  type = map(object({
    owner        = string
    project_code = string
    stage        = string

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
    }))
  }))

  # Validate Runtime Enum
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components : contains([
          "baremetal", "docker", "podman", "microk8s", "kubeadm", "rke2", "minikube", "talos", "external"
        ], c.runtime)
      ]
    ]))
    error_message = "Component runtime contains invalid values."
  }

  # Raft/consensus workloads require raw disks to preserve fsync latency; qcow2 suits other runtimes.
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components : contains(["raw", "qcow2"], c.os_disk_format)
      ]
    ]))
    error_message = "Component os_disk_format must be 'raw' or 'qcow2'."
  }

  # Validate Provider Enum
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components : contains(["kvm", "aws", "gcp", "azure", "vmware"], c.provider)
      ]
    ]))
    error_message = "Component provider must be one of: kvm, aws, gcp, azure, vmware."
  }

  # Validate Stage Enum
  validation {
    condition = alltrue([
      for k, v in var.service_catalog : contains(["production", "staging", "development"], v.stage)
    ])
    error_message = "Service stage must be one of: production, staging, development."
  }

  # Validate CIDR Index Requirements
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components :
        c.cidr_index > var.network_baseline.cidr_nat_offset && c.cidr_index <= var.network_baseline.cidr_index_max
      ]
    ]))
    error_message = "Component cidr_index must be greater than network_baseline.cidr_nat_offset and no greater than network_baseline.cidr_index_max."
  }

  # Validate Global CIDR Index Uniqueness
  validation {
    condition = length(flatten([
      for s in var.service_catalog : [
        for c in s.components : c.cidr_index
      ]
      ])) == length(distinct(flatten([
        for s in var.service_catalog : [
          for c in s.components : c.cidr_index
        ]
    ])))
    error_message = "Duplicate 'cidr_index' detected! Every component must have a unique CIDR index to avoid network collision."
  }

  # Validate Start IP < End IP
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components : c.ip_range.end_ip >= c.ip_range.start_ip
      ]
    ]))
    error_message = "Invalid reservation: 'end_ip' must be greater than or equal to 'start_ip'."
  }

  # Validate Boundary (1-254)
  validation {
    condition = alltrue(flatten([
      for s in var.service_catalog : [
        for c in s.components : c.ip_range.start_ip > 0 && c.ip_range.end_ip < 255
      ]
    ]))
    error_message = "Reservation out of bounds: IPs must be between 1 and 254."
  }

  # A leading, trailing, or doubled hyphen yields an empty word in every name which joins service and component.
  validation {
    condition = alltrue([
      for k, v in var.service_catalog : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", k))
    ])
    error_message = "Service names (keys) must only contain lowercase letters, numbers, and single hyphens between words."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in var.service_catalog : [
        for c_k, c_v in v.components : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", c_k))
      ]
    ]))
    error_message = "Component names (keys) must only contain lowercase letters, numbers, and single hyphens between words."
  }

  # This validation catches delimiter-free collisions such as "a-b"+"c" vs "a"+"b-c" inside _flat_catalog keys.
  validation {
    condition = (
      length(flatten([
        for k, v in var.service_catalog : [
          for c_k, c_v in v.components : "${k}-${c_k}"
        ]
        ])) == length(distinct(flatten([
          for k, v in var.service_catalog : [
            for c_k, c_v in v.components : "${k}-${c_k}"
          ]
      ])))
    )
    error_message = "Two (service, component) pairs produce the same composite key after concatenation. Rename one of the colliding service or component names to remove the ambiguity."
  }

  # Catches cross-service cluster_name collisions introduced when project_code deduplicates the service segment.
  validation {
    condition = (
      length(flatten([
        for k, v in var.service_catalog : [
          for c_k, c_v in v.components :
          (v.project_code == k || endswith(v.project_code, "-${k}")) ? "${v.project_code}-${c_k}" : "${v.project_code}-${k}-${c_k}"
        ]
        ])) == length(distinct(flatten([
          for k, v in var.service_catalog : [
            for c_k, c_v in v.components :
            (v.project_code == k || endswith(v.project_code, "-${k}")) ? "${v.project_code}-${c_k}" : "${v.project_code}-${k}-${c_k}"
          ]
      ])))
    )
    error_message = "Two (service, component) pairs produce the same deduplicated cluster_name. Rename one colliding service or component name."
  }

  # Validate Project Code Format
  validation {
    condition = alltrue([
      for k, v in var.service_catalog : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", v.project_code))
    ])
    error_message = "Project code must only contain lowercase letters, numbers, and single hyphens between words."
  }

  # Validate Ingress Subdomains Non-Empty
  # Every ingress entry must have at least one valid subdomain to ensure DNS generation.
  validation {
    condition = alltrue(flatten([
      for k, s in var.service_catalog : [
        for c_k, c in s.components : [
          for i_k, i_v in coalesce(c.ingress, {}) : length(i_v.subdomains) > 0
        ]
      ]
    ]))
    error_message = "Every ingress entry must define at least one subdomain."
  }

  # Validate Ingress Target Enum
  validation {
    condition = alltrue(flatten([
      for k, s in var.service_catalog : [
        for c_k, c in s.components : [
          for i_k, i_v in coalesce(c.ingress, {}) : contains(["vip", "vip_offset", "node"], i_v.target)
        ]
      ]
    ]))
    error_message = "Ingress target must be one of: vip, vip_offset, node."
  }

  # Validate Ingress vip_offset Bounds
  validation {
    condition = alltrue(flatten([
      for k, s in var.service_catalog : [
        for c_k, c in s.components : [
          for i_k, i_v in coalesce(c.ingress, {}) : (
            i_v.target != "vip_offset" || (
              i_v.ip_offset != null &&
              i_v.ip_offset != 0 &&
              var.network_baseline.host_vip_offset + i_v.ip_offset > 0 &&
              var.network_baseline.host_vip_offset + i_v.ip_offset < 255 &&
              (
                var.network_baseline.host_vip_offset + i_v.ip_offset < c.ip_range.start_ip ||
                var.network_baseline.host_vip_offset + i_v.ip_offset > c.ip_range.end_ip
              )
            )
          )
        ]
      ]
    ]))
    error_message = "Ingress target 'vip_offset' requires non-zero ip_offset within 1..254 and outside the component node ip_range."
  }

  # Validate Ingress node_index Bounds
  validation {
    condition = alltrue(flatten([
      for k, s in var.service_catalog : [
        for c_k, c in s.components : [
          for i_k, i_v in coalesce(c.ingress, {}) : (
            i_v.target != "node" || (
              i_v.node_index >= 0 &&
              i_v.node_index <= (c.ip_range.end_ip - c.ip_range.start_ip)
            )
          )
        ]
      ]
    ]))
    error_message = "Ingress target 'node' requires node_index within 0..(end_ip - start_ip)."
  }

  # Validate No Duplicate Hostnames Across Components of a Service (including implicit frontend default)
  validation {
    condition = alltrue([
      for k, s in var.service_catalog : (
        length(concat(
          flatten([
            for c_k, c in s.components : [
              for i_k, i_v in coalesce(c.ingress, {}) : i_v.subdomains
            ]
          ]),
          contains(keys(s.components), "frontend") && !contains(
            flatten([for i_k, i_v in coalesce(s.components["frontend"].ingress, {}) : i_v.subdomains]),
            k
          ) ? [k] : []
          )) == length(distinct(concat(
            flatten([
              for c_k, c in s.components : [
                for i_k, i_v in coalesce(c.ingress, {}) : i_v.subdomains
              ]
            ]),
            contains(keys(s.components), "frontend") && !contains(
              flatten([for i_k, i_v in coalesce(s.components["frontend"].ingress, {}) : i_v.subdomains]),
              k
            ) ? [k] : []
        )))
      )
    ])
    error_message = "Duplicate ingress hostname detected across components of the same service (including the implicit frontend default hostname)."
  }
}
