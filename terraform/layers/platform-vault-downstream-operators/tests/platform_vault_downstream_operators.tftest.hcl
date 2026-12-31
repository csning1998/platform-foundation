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

mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_vault_path = {
        owner_code = "platform-foundation"
        kv_paths = {
          "vault-downstream" = {
            frontend = {
              cluster_config = "platform-foundation/vault-downstream/frontend/cluster-config"
              init           = "platform-foundation/vault-downstream/frontend/init"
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
        name              = "talos"
        kubernetes_native = true
      }
      talos_cluster = {
        enabled = true
        hostonly_addresses = {
          "00" = "10.0.10.200"
        }
        cluster_issuer = {
          namespace = "cert-manager"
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

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  operator_chart_versions = {
    cert_manager = "v1.21.2"
    timeout      = 600
  }
}

run "installs_cert_manager_via_helm_release_and_verifies_required_crds" {
  command = plan

  assert {
    condition     = module.helm_chart_cert_manager[0].release.name == "cert-manager" && module.helm_chart_cert_manager[0].release.namespace == "cert-manager"
    error_message = "platform-vault-downstream-operators must install cert-manager via helm_release in the cluster_issuer namespace."
  }

  assert {
    condition     = contains(local.required_operator_crds, "certificates.cert-manager.io") && contains(local.required_operator_crds, "clusterissuers.cert-manager.io")
    error_message = "platform-vault-downstream-operators must verify both cert-manager CRDs consumed by provision-vault-downstream-frontend."
  }

  assert {
    condition     = length(output.required_crds_ready) == 2 && output.required_crds_ready["certificates.cert-manager.io"] == true && output.required_crds_ready["clusterissuers.cert-manager.io"] == true
    error_message = "required_crds_ready output must expose both verified cert-manager CRDs."
  }
}

run "skips_operator_installation_on_vm_runtime" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_frontend
    values = {
      outputs = {
        runtime = {
          name              = "ubuntu"
          kubernetes_native = false
        }
        talos_cluster = {
          enabled            = false
          hostonly_addresses = null
          cluster_issuer     = null
        }
      }
    }
  }

  assert {
    condition     = output.cert_manager_release == null
    error_message = "cert_manager_release output must be null on non-Kubernetes VM runtimes."
  }

  assert {
    condition     = length(output.required_crds_ready) == 0
    error_message = "required_crds_ready output must be empty on non-Kubernetes VM runtimes."
  }
}

run "fails_when_required_crd_is_not_established" {
  command = apply

  override_data {
    override_during = apply
    target          = data.kubernetes_resource.required_crds["certificates.cert-manager.io"]
    values = {
      object = {
        status = {
          conditions = [
            { type = "Established", status = "False" }
          ]
        }
      }
    }
  }

  expect_failures = [
    data.kubernetes_resource.required_crds["certificates.cert-manager.io"]
  ]
}
