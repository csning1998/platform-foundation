mock_provider "vault" {
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64 = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
      }
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}

override_data {
  target = data.terraform_remote_state.platform_harbor_upstream_frontend
  values = {
    outputs = {
      runtime = {
        name              = "rke2"
        kubernetes_native = true
      }
      rke2_cluster = {
        enabled       = true
        kubeconfig_kv = "example-owner/harbor-upstream/frontend/cluster-config/infrastructure/kubeconfig/example-harbor-upstream-frontend"
        node_ips      = ["172.16.128.200"]
      }
      talos_cluster = {
        enabled       = false
        kubeconfig_kv = null
        node_ips      = null
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://172.16.127.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        harbor-upstream = {
          frontend = {
            auth_mount   = "example-auth"
            role_name    = "example-role"
            wrapper_name = "example-wrapper"
          }
        }
      }
    }
  }
}

override_data {
  override_during = plan
  target          = data.kubernetes_resource.required_crds
  values = {
    object = {
      status = {
        conditions = [
          { type = "Established", status = "True" }
        ]
      }
    }
  }
}

override_data {
  override_during = plan
  target          = data.kubernetes_resource.external_secrets_webhooks
  values = {
    object = {
      webhooks = [
        {
          name = "validate.external-secrets.io"
          clientConfig = {
            caBundle = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
          }
        }
      ]
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  operator_chart_versions = {
    cert_manager     = "v1.21.2"
    external_secrets = "2.11.0"
    timeout          = 600
  }
}

run "installs_operators_via_helm_release_and_verifies_required_crds" {
  command = plan

  assert {
    condition     = module.helm_chart_cert_manager.release.name == "cert-manager" && module.helm_chart_external_secrets.release.name == "external-secrets"
    error_message = "platform-harbor-upstream-operators must install cert-manager and external-secrets via helm_release mode."
  }

  assert {
    condition     = contains(local.required_operator_crds, "certificates.cert-manager.io") && contains(local.required_operator_crds, "clusterissuers.cert-manager.io") && contains(local.required_operator_crds, "clustersecretstores.external-secrets.io") && contains(local.required_operator_crds, "externalsecrets.external-secrets.io")
    error_message = "platform-harbor-upstream-operators must verify all four CRDs consumed by platform-harbor-upstream-addons."
  }

  assert {
    condition     = length(output.required_crds_ready) == 4 && alltrue(values(output.required_crds_ready))
    error_message = "required_crds_ready output must expose all four verified CRDs."
  }

  assert {
    condition     = length(output.external_secrets_webhooks_ready) == 2 && output.external_secrets_webhooks_ready["externalsecret-validate"] == true && output.external_secrets_webhooks_ready["secretstore-validate"] == true
    error_message = "external_secrets_webhooks_ready must verify non-empty caBundle on both External Secrets ValidatingWebhookConfigurations."
  }
}

run "fails_when_external_secrets_webhook_ca_bundle_is_empty" {
  command = apply

  override_data {
    target = data.kubernetes_resource.external_secrets_webhooks
    values = {
      object = {
        webhooks = [
          {
            name = "validate.external-secrets.io"
            clientConfig = {
              caBundle = ""
            }
          }
        ]
      }
    }
  }

  expect_failures = [data.kubernetes_resource.external_secrets_webhooks]
}
