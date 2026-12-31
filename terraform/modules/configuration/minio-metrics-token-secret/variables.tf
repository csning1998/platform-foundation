
variable "target_config" {
  description = "Kubernetes target namespace and dedicated ServiceAccount for the tenant Alloy."
  type = object({
    namespace_name       = string
    service_account_name = string
  })

  validation {
    condition     = trimspace(var.target_config.service_account_name) != "" && trimspace(var.target_config.service_account_name) != "default"
    error_message = "target_config.service_account_name must name a dedicated non-default ServiceAccount."
  }
}

variable "vault_config" {
  description = "Vault connection, Kubernetes auth mount, role, and KV secret key coordinates."
  type = object({
    endpoint        = string
    ca_bundle_b64   = string
    auth_mount_path = string
    role_name       = string
    kv_key          = string
  })
}
