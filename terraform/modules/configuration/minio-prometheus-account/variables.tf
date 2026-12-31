
variable "account_config" {
  description = "MinIO IAM user name, Vault KV path, and write-only secret rotation version."
  type = object({
    user_name         = string
    vault_secret_path = string
    secret_version    = optional(number, 1)
  })
}
