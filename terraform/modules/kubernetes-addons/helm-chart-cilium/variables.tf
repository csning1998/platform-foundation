
variable "helm_config" {
  description = "Helm chart render parameters. The chart_repository is the OCI repository which stores the chart, for example the Harbor Origin project of the replicated charts. The kubernetes_version overrides the provider default for the chart constraint check."
  type = object({
    chart_repository   = string
    version            = string
    kubernetes_version = string
  })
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
}

variable "hubble_config" {
  description = "Hubble settings. An enabled Hubble mounts the Secrets of the hubble_tls_certificates output, which the caller MUST issue."
  type = object({
    enabled = optional(bool, false)
  })
  default = {}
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
