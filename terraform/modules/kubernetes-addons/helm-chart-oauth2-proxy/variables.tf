
variable "helm_config" {
  description = "Helm repository, chart version, release name, and namespace parameters for oauth2-proxy."
  type = object({
    chart_repository = string
    version          = optional(string, "10.7.1")
    release_name     = optional(string, "oauth2-proxy")
    namespace        = string
    create_namespace = optional(bool, false)
    timeout          = optional(number, 300)
  })
}

variable "proxy_config" {
  description = "OIDC proxy configuration reading credentials from an existing Kubernetes Secret."
  type = object({
    existing_secret_name = string
    provider_type        = optional(string, "oidc")
    oidc_issuer_url      = string
    redirect_url         = string
    upstreams            = list(string)
    email_domains        = optional(list(string), ["*"])
    cookie_secure        = optional(bool, true)
    replica_count        = optional(number, 1)
    extra_args           = optional(map(string), {})
    provider_ca_config_map = optional(object({
      name       = string
      key        = optional(string, "ca.crt")
      mount_path = optional(string, "/etc/oauth2-proxy/ca")
    }))
  })

  validation {
    condition     = length(var.proxy_config.upstreams) > 0
    error_message = "proxy_config.upstreams MUST contain at least one upstream URL."
  }
}
