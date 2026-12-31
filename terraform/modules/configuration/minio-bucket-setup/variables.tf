
variable "minio_tenants" {
  description = "Map of buckets and users to create"
  type = map(object({
    user_name      = string
    enable_version = bool
    policy_rw      = bool
  }))
}

variable "minio_config" {
  description = "MinIO server endpoint and Vault KV prefix for storing generated S3 credentials."
  type = object({
    server_url               = string
    vault_secret_path_prefix = string
  })
}
