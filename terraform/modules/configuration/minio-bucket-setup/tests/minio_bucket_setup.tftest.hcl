mock_provider "minio" {}
mock_provider "vault" {}

variables {
  minio_tenants = {
    versioned-rw = {
      user_name      = "versioned-rw-user"
      enable_version = true
      policy_rw      = true
    }
    plain-ro = {
      user_name      = "plain-ro-user"
      enable_version = false
      policy_rw      = false
    }
  }
  minio_config = {
    server_url               = "https://minio.example.internal"
    vault_secret_path_prefix = "example/app/s3"
  }
}

run "enforces_versioning_policy_rw_and_write_only_secrets" {
  command = plan

  assert {
    condition     = contains(keys(minio_s3_bucket_versioning.versioning), "versioned-rw")
    error_message = "Buckets with enable_version = true must configure minio_s3_bucket_versioning."
  }

  assert {
    condition     = !contains(keys(minio_s3_bucket_versioning.versioning), "plain-ro")
    error_message = "Buckets with enable_version = false must not configure minio_s3_bucket_versioning."
  }

  assert {
    condition     = contains(jsondecode(minio_iam_policy.bucket_policies["versioned-rw"].policy).Statement[1].Action, "s3:PutObject")
    error_message = "Read-write tenants must include s3:PutObject."
  }

  assert {
    condition     = !contains(jsondecode(minio_iam_policy.bucket_policies["plain-ro"].policy).Statement[0].Action, "s3:ListBucketMultipartUploads")
    error_message = "Read-only tenants must omit s3:ListBucketMultipartUploads."
  }

  assert {
    condition     = !contains(jsondecode(minio_iam_policy.bucket_policies["plain-ro"].policy).Statement[1].Action, "s3:PutObject")
    error_message = "Read-only tenants must omit s3:PutObject."
  }

  assert {
    condition     = !contains(jsondecode(minio_iam_policy.bucket_policies["plain-ro"].policy).Statement[1].Action, "s3:DeleteObject")
    error_message = "Read-only tenants must omit s3:DeleteObject."
  }

  assert {
    condition     = vault_kv_secret_v2.s3_credentials["versioned-rw"].data_json_wo_version == 1
    error_message = "vault_kv_secret_v2.s3_credentials must use data_json_wo_version."
  }

  assert {
    condition     = !contains(keys(output.service_accounts["versioned-rw"]), "secret_key")
    error_message = "output.service_accounts must exclude secret_key."
  }
}
