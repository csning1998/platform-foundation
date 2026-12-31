
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "image_config" {
  description = "Guest VM OS and Packer image coordinates for Harbor Upstream service."
  type = object({
    distro          = string
    version         = string
    service         = string
    service_version = optional(string, null)
    path_override   = optional(string, null)
  })

  validation {
    condition     = contains(["ubuntu", "fedora", "rhel", "rocky"], var.image_config.distro)
    error_message = "image_config.distro must be one of: ubuntu, fedora, rhel, rocky."
  }

  validation {
    condition     = can(regex("^[0-9]+(\\.[0-9]+)?$", var.image_config.version))
    error_message = "image_config.version must match a numeric release such as 26.04 or 44."
  }
}

variable "service_config" {
  description = "Compute and catalog topology per role for Harbor Upstream service."
  type = map(object({
    catalog = object({
      service   = string
      component = string
    })
    primary      = optional(bool, false)
    role         = optional(string, null)
    network_tier = optional(string, "default")
    nodes = optional(map(object({
      ip_suffix            = number
      vcpu                 = number
      ram_size             = number
      os_disk_capacity_gib = optional(number)
      extra_networks       = optional(map(string), {})
    })), {})
    volume = optional(object({
      name   = string
      device = optional(string, "/dev/vdb")
      }), {
      name   = "harbor-data"
      device = "/dev/vdb"
    })
  }))
}

variable "talos_config" {
  description = "Talos settings: the Talos release matching packer/output/talos-<version>/, the Kubernetes version, the installer registry, and the KubePrism port. Required on the Talos runtime."
  type = object({
    talos_version      = string
    kubernetes_version = string
    installer_registry = string
    kubeprism_port     = optional(number, 7445)
  })
  default = null
}

variable "helm_chart_version" {
  description = "Helm chart versions for Talos bootstrap inlineManifests. cilium is required on the Talos runtime; cert-manager and external-secrets reside in platform-harbor-upstream-operators."
  type = object({
    cilium = optional(string)
  })
  default = null
}
