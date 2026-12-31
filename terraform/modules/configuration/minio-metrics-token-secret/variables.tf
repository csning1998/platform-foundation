
variable "target_config" {
  description = "Kubernetes target namespace where the tenant Alloy runs."
  type = object({
    namespace_name = string
  })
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
