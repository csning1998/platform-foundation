
variable "minio_tenants" {
  description = "Map of buckets and users to create"
  type = map(object({
    user_name      = string
    enable_version = bool
    policy_rw      = bool
  }))
}

variable "minio_config" {
  description = "MinIO server endpoint, Vault KV prefix, and write-only secret rotation version."
  type = object({
    server_url               = string
    vault_secret_path_prefix = string
    secret_version           = optional(number, 1)
  })
}
