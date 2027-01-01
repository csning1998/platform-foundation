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

mock_provider "kubernetes" {}
mock_provider "helm" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          harbor-upstream = {
            frontend = {
              cluster_name = "example-harbor-upstream-frontend"
            }
          }
        }
      }
      foundation_pki = {
        map = {
          harbor-upstream-frontend = {
            dns_san = ["harbor-upstream.example.internal"]
            ou      = ["platform"]
          }
        }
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
              app = "example-owner/harbor-upstream/frontend/app"
            }
          }
        }
      }
      vault_downstream_operators = {
        harbor-upstream = {
          frontend = {
            auth_mount              = "example-auth"
            role_name               = "example-role"
            wrapper_name            = "example-wrapper"
            cluster_issuer_policy   = "example-cluster-issuer-policy"
            external_secrets_policy = "example-external-secrets-policy"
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
      vault_downstream_pki_configuration = {
        path = "pki-intermediate"
        leaf_roles = {
          harbor-upstream-frontend = {
            name = "example-harbor-upstream-frontend"
          }
        }
      }
      trust_bundle_pem = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_harbor_upstream_frontend
  values = {
    outputs = {
      runtime = {
        name              = "rke2"
        kubernetes_native = true
      }
      harbor_upstream_endpoint = {
        fqdn        = "harbor-upstream.example.internal"
        service_vip = "172.16.128.250"
        pki_key     = "harbor-upstream-frontend"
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
  target = data.terraform_remote_state.platform_harbor_upstream_operators
  values = {
    outputs = {
      cert_manager_release = {
        name      = "cert-manager"
        namespace = "cert-manager"
        version   = "v1.21.2"
      }
      external_secrets_release = {
        name      = "external-secrets"
        namespace = "external-secrets"
        version   = "2.11.0"
      }
      required_crds_ready = {
        "certificates.cert-manager.io"            = true
        "clusterissuers.cert-manager.io"          = true
        "clustersecretstores.external-secrets.io" = true
        "externalsecrets.external-secrets.io"     = true
      }
    }
  }
}

override_data {
  target = data.kubernetes_config_map_v1.root_ca
  values = {
    data = {
      "ca.crt" = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  harbor_addon_config = {
    namespace                            = "harbor"
    local_path_provisioner_chart_version = "0.0.37"
    local_path_node_path                 = "/data/harbor"
    harbor_chart_version                 = "1.18.6"
  }
}

run "consumes_operators_layer_before_planning_cr_manifests" {
  command = plan

  assert {
    condition     = local.state.platform_harbor_upstream_operators.required_crds_ready["clusterissuers.cert-manager.io"] == true && local.state.platform_harbor_upstream_operators.required_crds_ready["clustersecretstores.external-secrets.io"] == true
    error_message = "platform-harbor-upstream-addons must depend on platform-harbor-upstream-operators CRD verification."
  }
}

run "mounts_downstream_pki_trust_bundle_into_harbor_release" {
  command = plan

  assert {
    condition     = module.helm_chart_harbor.ca_bundle_secret_name == "harbor-ca-bundle"
    error_message = "platform-harbor-upstream-addons must pass the Downstream PKI trust bundle to helm-chart-harbor for harbor-core Keycloak OIDC TLS verification."
  }
}

run "reuses_shared_pki_role_with_ecdsa_384_certificate" {
  command = plan

  assert {
    condition     = module.vault_auth_harbor.cluster_issuer.owns_pki_role == false && module.vault_auth_harbor.cluster_issuer.pki_role_name == "example-harbor-upstream-frontend"
    error_message = "platform-harbor-upstream-addons must reuse the PKI role owned by security-vault-downstream-pki."
  }

  assert {
    condition     = module.manifest_certificate.certificate.private_key_size == 384
    error_message = "Harbor TLS Certificate must use ECDSA 384 to match the Downstream Vault PKI role."
  }
}

run "enables_trivy_by_default" {
  command = plan

  assert {
    condition     = var.harbor_addon_config.enable_trivy == true
    error_message = "platform-harbor-upstream-addons must enable Trivy vulnerability scanning by default."
  }
}
