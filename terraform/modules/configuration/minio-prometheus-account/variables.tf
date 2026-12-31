
variable "account_config" {
  description = "MinIO IAM user name and full Vault KV path for storing Prometheus scrape credentials."
  type = object({
    user_name         = string
    vault_secret_path = string
  })
}
