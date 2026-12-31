
variable "ingress_config" {
  description = "IngressClass name and PROXY protocol v2 behavior for ingress-nginx."
  type = object({
    class_name         = optional(string, "nginx")
    use_proxy_protocol = optional(bool, true)
  })
  default = {}
}

variable "chart_config" {
  description = "OCI registry host and Harbor project hosting the ingress-nginx Helm chart."
  type = object({
    image_registry = string
    chart_project  = string
  })
}
