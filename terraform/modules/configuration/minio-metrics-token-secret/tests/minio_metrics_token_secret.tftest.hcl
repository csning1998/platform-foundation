mock_provider "kubernetes" {}

variables {
  target_config = {
    namespace_name       = "observability"
    service_account_name = "alloy-minio-metrics"
  }
  vault_config = {
    endpoint        = "https://vault.example.internal:8200"
    ca_bundle_b64   = "ZXhhbXBsZQ=="
    auth_mount_path = "k8s"
    role_name       = "alloy-minio-metrics"
    kv_key          = "example/observability/app/minio_prometheus"
  }
}

run "uses_dedicated_service_account" {
  command = plan

  assert {
    condition     = kubernetes_manifest.observability_vault_secret_store.manifest.spec.provider.vault.auth.kubernetes.serviceAccountRef.name == "alloy-minio-metrics"
    error_message = "SecretStore must bind the configured dedicated ServiceAccount."
  }
}

run "rejects_default_service_account" {
  command = plan

  variables {
    target_config = {
      namespace_name       = "observability"
      service_account_name = "default"
    }
  }

  expect_failures = [
    var.target_config,
  ]
}
