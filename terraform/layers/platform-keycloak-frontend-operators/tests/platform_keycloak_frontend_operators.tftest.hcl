mock_provider "vault" {
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
        username_puller              = "robot$puller"
        password_puller              = "mock-puller-password"  # gitleaks:allow
      }
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          keycloak = {
            frontend = { cluster_name = "example-keycloak-frontend" }
          }
        }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          keycloak = {
            frontend = { cluster_config = "example-owner/keycloak/frontend/cluster" }
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_keycloak_frontend
  values = {
    outputs = {
      runtime = {
        name              = "talos"
        kubernetes_native = true
      }
      keycloak_endpoint = {
        fqdn = "keycloak.example.internal"
      }
      talos_cluster = {
        hostonly_addresses = { "00" = "172.16.130.200" }
        cluster_issuer     = { namespace = "cert-manager" }
        external_secrets   = { namespace = "external-secrets" }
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
      foundation_vault_path = {
        kv_paths = {
          harbor-upstream = {
            frontend = {
              robot = "example-owner/harbor-upstream/frontend/robot"
            }
          }
        }
      }
      vault_downstream_operators = {
        keycloak = {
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
  target = data.terraform_remote_state.security_vault_downstream_pki
  values = {
    outputs = {
      vault_bastion_pki_trust_anchors = {
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_harbor_upstream_frontend
  values = {
    outputs = {
      harbor_upstream_registry_mirror = {
        host             = "harbor.example.internal"
        chart_repository = "oci://harbor.example.internal/helm-charts"
      }
      harbor_upstream_flux_oci = {
        example-owner = {
          services = {
            "keycloak/frontend" = "oci://harbor.example.internal/flux-example-owner/keycloak/frontend"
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
    flux2            = "2.20.0"
    timeout          = 600
  }
  flux_config = {
    enabled          = true
    repository_name  = "keycloak-frontend-manifests"
    artifact_tag     = "v1"
    auth_secret_name = "harbor-upstream-oci-auth"
    interval         = "5m"
  }
}

run "installs_operators_and_flux2_via_helm_release_and_verifies_crds" {
  command = plan

  assert {
    condition     = output.cert_manager_release.name == "cert-manager" && output.external_secrets_release.name == "external-secrets" && !contains(keys(output.flux), "oci_metadata") && output.flux_bootstrap.auth_secret_name == "harbor-upstream-oci-auth"
    error_message = "platform-keycloak-frontend-operators must omit dead oci_metadata while keeping flux_bootstrap intact."
  }

  assert {
    condition     = local.harbor_oci_registry_url == "oci://harbor.example.internal" && local.harbor_robot_kv_path == "example-owner/harbor-upstream/frontend/robot"
    error_message = "platform-keycloak-frontend-operators must wire private Harbor OCI registry URL and downstream Vault robot path for Helm pulls."
  }

  assert {
    condition     = length(output.required_crds_ready) == 7 && alltrue(values(output.required_crds_ready))
    error_message = "required_crds_ready must verify all seven operator and Flux CRDs including helmrepositories.source.toolkit.fluxcd.io."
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

run "skips_talos_operators_and_webhooks_on_vm_runtime" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_keycloak_frontend
    values = {
      outputs = {
        runtime = {
          name              = "ubuntu"
          kubernetes_native = false
        }
        keycloak_endpoint = {
          fqdn = "keycloak.example.internal"
        }
        talos_cluster = {
          hostonly_addresses = {}
          cluster_issuer     = { namespace = "cert-manager" }
          external_secrets   = { namespace = "external-secrets" }
        }
      }
    }
  }

  assert {
    condition     = output.flux == null && output.flux_bootstrap == null && length(output.required_crds_ready) == 0 && length(output.external_secrets_webhooks_ready) == 0
    error_message = "VM runtime must skip Talos operators, Flux outputs, CRD checks, and External Secrets webhook checks."
  }
}
