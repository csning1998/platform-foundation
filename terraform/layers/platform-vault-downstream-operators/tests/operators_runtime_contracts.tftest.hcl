mock_provider "vault" {}
mock_provider "vault" {
  alias           = "bastion"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
      }
    }
  }
}
mock_provider "talos" {}
mock_provider "helm" {}
mock_provider "kubernetes" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_vault_path = {
        kv_paths = {
          "vault-downstream" = {
            "frontend" = {
              cluster_config = "platform-foundation/vault-downstream/frontend/cluster-config"
            }
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_vault_downstream_frontend
  values = {
    outputs = {
      runtime = {
        kubernetes_native = false
      }
      talos_cluster = null
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.invalid/api/v4/projects/1/terraform/state"
}

run "vm_runtime_plans_without_operator_chart_versions" {
  command = plan

  assert {
    condition     = local.is_runtime_talos == false
    error_message = "Non-Talos runtime must plan as a no-op without requiring operator_chart_versions."
  }
}

run "talos_runtime_rejects_missing_operator_chart_versions" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_frontend
    values = {
      outputs = {
        runtime = {
          kubernetes_native = true
        }
        talos_cluster = {
          cluster_issuer = {
            namespace = "cert-manager"
          }
          hostonly_addresses = {
            "00" = "172.16.127.200"
          }
        }
      }
    }
  }

  expect_failures = [
    terraform_data.talos_inputs_validation,
  ]
}
