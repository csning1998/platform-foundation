
# 1. Establish Buckets
resource "minio_s3_bucket" "buckets" {
  for_each = var.minio_tenants
  bucket   = each.key
  acl      = "private"
}

resource "minio_s3_bucket_versioning" "versioning" {
  for_each = { for k, v in var.minio_tenants : k => v if v.enable_version }
  bucket   = minio_s3_bucket.buckets[each.key].bucket

  versioning_configuration {
    status = "Enabled"
  }
}

# 2. Establish IAM User
resource "minio_iam_user" "users" {
  for_each      = var.minio_tenants
  name          = each.value.user_name
  force_destroy = true
}

# 3. Establish Service Account (aminueza/minio 3.12.0 lacks secret_key_wo)
resource "minio_iam_service_account" "keys" {
  for_each    = var.minio_tenants
  target_user = minio_iam_user.users[each.key].name
}

# 4. Define IAM Policy
resource "minio_iam_policy" "bucket_policies" {
  for_each = var.minio_tenants

  name = "${each.key}-policy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = concat(
          [
            "s3:ListBucket",
            "s3:GetBucketLocation"
          ],
          each.value.policy_rw ? ["s3:ListBucketMultipartUploads"] : []
        ),
        Resource = "arn:aws:s3:::${each.key}"
      },
      {
        Effect = "Allow",
        Action = concat(
          ["s3:GetObject"],
          each.value.policy_rw ? [
            "s3:PutObject",
            "s3:DeleteObject",
            "s3:ListMultipartUploadParts",
            "s3:AbortMultipartUpload"
          ] : []
        ),
        Resource = "arn:aws:s3:::${each.key}/*"
      }
    ]
  })
}

# 5. Bind Policy
resource "minio_iam_user_policy_attachment" "attachments" {
  for_each = var.minio_tenants

  user_name   = minio_iam_user.users[each.key].name
  policy_name = minio_iam_policy.bucket_policies[each.key].name
}

# 6. Write credentials back to Vault without persisting secrets in state
resource "vault_kv_secret_v2" "s3_credentials" {
  for_each = var.minio_tenants

  mount = "secret"
  name  = "${var.minio_config.vault_secret_path_prefix}/${each.key}"

  data_json_wo = jsonencode({
    bucket     = each.key
    access_key = minio_iam_service_account.keys[each.key].access_key
    secret_key = minio_iam_service_account.keys[each.key].secret_key
    endpoint   = var.minio_config.server_url
  })
  data_json_wo_version = var.minio_config.secret_version
}
