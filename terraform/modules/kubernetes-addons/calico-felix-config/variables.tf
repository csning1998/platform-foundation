variable "felix_config" {
  description = "FelixConfiguration manifest parameters. Keeping remove_external_routes false preserves externally managed static routes."
  type = object({
    name                   = optional(string, "default")
    remove_external_routes = optional(bool, false)
  })
  default = {}
}
