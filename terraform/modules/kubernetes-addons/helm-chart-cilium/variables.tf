
variable "helm_config" {
  description = "Helm chart parameters. mode selects template (rendered for Talos inlineManifests) or release (installed via helm_release). The chart_repository is the OCI repository storing the chart, for example the Harbor Origin project of the replicated charts. The kubernetes_version overrides the provider default for template checks."
  type = object({
    chart_repository   = string
    version            = string
    kubernetes_version = optional(string)
    mode               = optional(string, "template")
    wait               = optional(bool, true)
    timeout            = optional(number, 600)
  })

  validation {
    condition     = contains(["template", "release"], var.helm_config.mode)
    error_message = "helm_config.mode MUST be \"template\" or \"release\"."
  }

  validation {
    condition     = var.helm_config.mode != "template" || (var.helm_config.kubernetes_version != null && trimspace(var.helm_config.kubernetes_version) != "")
    error_message = "helm_config.kubernetes_version MUST be set when helm_config.mode is \"template\"."
  }
}

variable "cilium_config" {
  description = "Cilium values. The operator replica count follows node_count up to two, since the chart places replicas on separate nodes. The VXLAN overhead of 50 bytes yields a pod route MTU of mtu minus 50. A null gateway_api disables the Gateway API, and its digest pins the downloaded standard-install.yaml."
  type = object({
    kubeprism_port = optional(number, 7445)
    node_count     = number
    mtu            = number
    cluster_name   = optional(string, "default")
    cluster_id     = optional(number, 0)
    gateway_api = optional(object({
      version = string
      sha256  = string
    }))
  })

  validation {
    condition     = var.cilium_config.cluster_id >= 0 && var.cilium_config.cluster_id <= 255
    error_message = "cilium_config.cluster_id must be between 0 and 255."
  }

  validation {
    condition = (
      length(var.cilium_config.cluster_name) >= 1 &&
      length(var.cilium_config.cluster_name) <= 32 &&
      can(regex("^([a-z0-9][-a-z0-9]*)?[a-z0-9]$", var.cilium_config.cluster_name)) &&
      !(var.cilium_config.cluster_name == "default" && var.cilium_config.cluster_id != 0)
    )
    error_message = "cilium_config.cluster_name must be 1-32 lowercase alphanumeric or '-' characters, start and end with an alphanumeric character, and not be \"default\" when cluster_id != 0."
  }
}

variable "hubble_config" {
  description = "Hubble settings. An enabled Hubble mounts the Secrets of the hubble_tls_certificates output, which the caller MUST issue."
  type = object({
    enabled = optional(bool, false)
  })
  default = {}
}

variable "telemetry_config" {
  description = "Opt-in Prometheus telemetry settings for cilium-agent, cilium-operator, and Hubble metrics. Disabled by default to preserve existing manifests."
  type = object({
    enabled                = optional(bool, false)
    metrics_service        = optional(bool, true)
    agent_port             = optional(number, 9962)
    operator_port          = optional(number, 9963)
    hubble_port            = optional(number, 9965)
    metrics_path           = optional(string, "/metrics")
    enable_open_metrics    = optional(bool, false)
    hubble_metrics_tls     = optional(bool, false)
    hubble_enabled_metrics = optional(list(string), ["dns", "drop", "tcp", "flow", "port-distribution", "icmp", "http"])
  })
  default = {}

  validation {
    condition = (
      var.telemetry_config.agent_port >= 1 && var.telemetry_config.agent_port <= 65535 &&
      var.telemetry_config.operator_port >= 1 && var.telemetry_config.operator_port <= 65535 &&
      var.telemetry_config.hubble_port >= 1 && var.telemetry_config.hubble_port <= 65535
    )
    error_message = "telemetry_config ports must be between 1 and 65535."
  }

  validation {
    condition = (
      length(distinct([
        var.telemetry_config.agent_port,
        var.telemetry_config.operator_port,
        var.telemetry_config.hubble_port,
      ])) == 3
    )
    error_message = "telemetry_config agent_port, operator_port, and hubble_port must be distinct."
  }

  validation {
    condition     = startswith(var.telemetry_config.metrics_path, "/")
    error_message = "telemetry_config.metrics_path must start with '/'."
  }

  validation {
    condition     = !var.telemetry_config.enabled || length(var.telemetry_config.hubble_enabled_metrics) > 0
    error_message = "Enabled telemetry_config requires at least one entry in hubble_enabled_metrics."
  }
}

variable "clustermesh_config" {
  description = "ClusterMesh settings. When enabled, exposes clustermesh-apiserver via LoadBalancer VIP, issues TLS via cert-manager, and mounts the shared mesh CA ConfigMap."
  type = object({
    enabled                  = optional(bool, false)
    apiserver_vip            = optional(string)
    issuer_name              = optional(string)
    issuer_kind              = optional(string, "ClusterIssuer")
    mesh_ca_pem              = optional(string)
    ca_bundle_configmap_name = optional(string, "cilium-mesh-ca")
    apiserver_replicas       = optional(number, 1)
    max_connected_clusters   = optional(number, 255)
    clusters = optional(list(object({
      name    = string
      address = string
      port    = optional(number, 2379)
      ips     = list(string)
    })), [])
  })
  default = {}

  validation {
    condition = (
      !var.clustermesh_config.enabled || (
        var.clustermesh_config.apiserver_vip != null && trimspace(var.clustermesh_config.apiserver_vip) != "" &&
        var.clustermesh_config.issuer_name != null && trimspace(var.clustermesh_config.issuer_name) != "" &&
        var.clustermesh_config.mesh_ca_pem != null && trimspace(var.clustermesh_config.mesh_ca_pem) != ""
      )
    )
    error_message = "Enabled clustermesh_config requires non-empty apiserver_vip, issuer_name, and mesh_ca_pem."
  }

  validation {
    condition = (
      !var.clustermesh_config.enabled || (
        var.cilium_config.cluster_id >= 1 &&
        var.cilium_config.cluster_id <= 255 &&
        var.cilium_config.cluster_name != "default"
      )
    )
    error_message = "Enabled clustermesh_config requires cilium_config.cluster_id between 1 and 255 and a non-default cluster_name."
  }

  validation {
    condition = (
      !var.clustermesh_config.enabled ||
      !strcontains(coalesce(var.clustermesh_config.mesh_ca_pem, ""), "PRIVATE KEY")
    )
    error_message = "clustermesh_config.mesh_ca_pem must contain only public CA certificates, never private keys."
  }
}
