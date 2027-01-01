
resource "vault_policy" "metrics_reader" {
  provider = vault.downstream

  name = "platform-metrics-reader"
  policy = jsonencode({
    path = {
      "sys/metrics" = {
        capabilities = ["read"]
      }
      "auth/token/lookup-self" = {
        capabilities = ["read"]
      }
      "auth/token/renew-self" = {
        capabilities = ["update"]
      }
    }
  })
}

resource "vault_token" "observability_vault_metrics" {
  provider = vault.downstream

  display_name      = "platform-observability-vault-metrics"
  policies          = [vault_policy.metrics_reader.name]
  no_parent         = true
  no_default_policy = true
  renewable         = true
  period            = "720h"
  renew_min_lease   = 1296000
  renew_increment   = 2592000
}

# Write-only payload avoids duplicating client_token in KV state until platform-observability migrates to direct SPIRE JWT auth.
resource "vault_kv_secret_v2" "observability_vault_metrics_token" {
  provider = vault.downstream

  mount = vault_mount.kv.path
  name  = "platform-observability/observability/app/vault_metrics_token"
  data_json_wo = jsonencode({
    token = vault_token.observability_vault_metrics.client_token
  })
  data_json_wo_version = 1

  lifecycle {
    precondition {
      condition     = contains(keys(local.external_owners), "platform-observability")
      error_message = "platform-observability MUST be registered in external_owners before publishing vault_metrics_token."
    }
  }
}
