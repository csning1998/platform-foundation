
output "service_accounts" {
  description = "Non-secret identifiers for each tenant service account."
  value = {
    for k, v in minio_iam_service_account.keys : k => {
      access_key = v.access_key
    }
  }
}
