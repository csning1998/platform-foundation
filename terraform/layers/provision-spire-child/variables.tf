
variable "gitlab_terraform_state_base" {
  description = "Specifies the GitLab Terraform state API URL of the project hosting every state of the repository, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/.+/projects/[0-9]+/terraform/state$", var.gitlab_terraform_state_base))
    error_message = "gitlab_terraform_state_base must match https://<host>/<api path>/projects/<project ID>/terraform/state."
  }
}

variable "chart_versions" {
  description = "Helm chart versions for the SPIRE child stack."
  type = object({
    spire_nested           = string
    local_path_provisioner = string
  })
}

variable "spire_child_ca_config" {
  description = "Subject settings for the child SPIRE server intermediate CA certificate."
  type = object({
    subject_country = string
  })
}

variable "observability_config" {
  description = "Observability scraper subnets allowed to reach SPIRE Child Prometheus telemetry via loadBalancerSourceRanges."
  type = object({
    scraper_cidrs = optional(list(string), ["172.16.155.0/24"])
  })
  default = {}

  validation {
    condition     = alltrue([for cidr in var.observability_config.scraper_cidrs : can(cidrnetmask(cidr))])
    error_message = "observability_config.scraper_cidrs must contain valid IPv4 CIDR blocks."
  }
}
