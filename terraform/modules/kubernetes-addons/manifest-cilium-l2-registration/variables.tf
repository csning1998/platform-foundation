
variable "service_config" {
  description = "Selector-less LoadBalancer Service and matching EndpointSlice registration parameters. spec.externalIPs and spec.selector are omitted from the schema to satisfy admission boundaries."
  type = object({
    name                = string
    namespace           = string
    managed_by          = optional(string, "terraform")
    labels              = optional(map(string), {})
    annotations         = optional(map(string), {})
    load_balancer_class = optional(string)
    endpoint_addresses  = list(string)
    ports = list(object({
      name         = string
      port         = number
      target_port  = number
      protocol     = optional(string, "TCP")
      app_protocol = optional(string, "https")
    }))
  })

  validation {
    condition     = length(var.service_config.ports) > 0
    error_message = "service_config.ports MUST contain at least one port entry."
  }

  validation {
    condition     = length(var.service_config.endpoint_addresses) > 0
    error_message = "service_config.endpoint_addresses MUST contain at least one IPv4 backend address."
  }

  validation {
    condition     = alltrue([for addr in var.service_config.endpoint_addresses : !strcontains(addr, ":") && can(cidrhost("${addr}/32", 0))])
    error_message = "Every entry in service_config.endpoint_addresses MUST be a valid IPv4 address."
  }
}
