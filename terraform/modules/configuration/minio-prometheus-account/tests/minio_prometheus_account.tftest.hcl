mock_provider "minio" {
  mock_resource "minio_iam_service_account" {
    defaults = {
      access_key = "EXAMPLEACCESSKEY"
      secret_key = "examplesecretkey"
    }
  }
}
mock_provider "vault" {}
mock_provider "local" {
  mock_ephemeral "local_command" {
    defaults = {
      stdout = "{\"signature\":\"ZXhhbXBsZS1zaWc\"}"
    }
  }
}

variables {
  account_config = {
    user_name         = "observability-minio-prometheus"
    vault_secret_path = "example/observability/app/minio_prometheus"
  }
}

run "uses_write_only_credentials_and_ephemeral_signing" {
  command = plan

  assert {
    condition     = vault_kv_secret_v2.this.data_json_wo_version == 1
    error_message = "vault_kv_secret_v2.this must use data_json_wo_version."
  }

  assert {
    condition     = vault_kv_secret_v2.this.data_json == null
    error_message = "vault_kv_secret_v2.this must not set plaintext data_json."
  }

  assert {
    condition     = contains(jsondecode(minio_iam_policy.this.policy).Statement[0].Action, "admin:Prometheus")
    error_message = "Prometheus account policy must remain scoped to admin:Prometheus."
  }
}
