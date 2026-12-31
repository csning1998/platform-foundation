
variable "dns_config" {
  description = "CoreDNS host overrides, cluster domain, and optional full Corefile replacement."
  type = object({
    hosts           = optional(map(string), {})
    cluster_domain  = optional(string, "cluster.local")
    custom_corefile = optional(string)
  })
  default = {}
}
