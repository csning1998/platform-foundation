
resource "vault_policy" "metrics_reader" {
  provider = vault.downstream

  name = "platform-metrics-reader"
  policy = jsonencode({
    path = {
      "sys/metrics" = {
        capabilities = ["read"]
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
  renew_min_lease   = 86400
  renew_increment   = 2592000
}

resource "vault_kv_secret_v2" "observability_vault_metrics_token" {
  provider = vault.downstream

  mount = vault_mount.kv.path
  name  = "platform-observability/observability/app/vault_metrics_token"
  data_json = jsonencode({
    token = vault_token.observability_vault_metrics.client_token
  })

  lifecycle {
    precondition {
      condition     = contains(keys(local.external_owners), "platform-observability")
      error_message = "platform-observability MUST be registered in external_owners before publishing vault_metrics_token."
    }
  }
}
