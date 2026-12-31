mock_provider "vault" {
  alias           = "downstream"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        harbor_upstream_admin_password = "mock-admin-password"  # gitleaks:allow
        client_id                      = "vault-infra"
        client_secret                  = "mock-client-secret"
        content_b64                    = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64       = "QUFF"
        talos_client_certificate_b64   = "QUFF"
        talos_client_key_b64           = "QUFF"
      }
    }
  }
}

mock_provider "harbor" {}
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.platform_vault_downstream_frontend
  values = {
    outputs = {
      vault_downstream_endpoint = { address = "https://172.16.127.250:443" }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        vault-downstream = {
          frontend = {
            auth_mount = "example-auth"
            role_name  = "example-role"
          }
        }
      }
      foundation_vault_path = {
        kv_paths = {
          harbor-upstream = {
            frontend = { app = "example-owner/harbor-upstream/frontend/app" }
          }
          cilium = {
            hubble = { cluster_config = "example-owner/cilium/hubble/cluster" }
          }
        }
        oidc_client_base_path = "example-owner/keycloak/frontend/oidc-client"
        oidc_client_paths = {
          harbor_upstream_frontend = "example-owner/keycloak/frontend/oidc-client/harbor-upstream-frontend"
          vault_frontend           = "example-owner/keycloak/frontend/oidc-client/vault-frontend"
        }
        addon_paths = {
          hubble_ui = "example-owner/cilium/hubble/addon/hubble-ui"
        }
      }
      foundation_pki = {
        map = {
          vault-downstream-frontend = {
            dns_san = ["vault.example.internal"]
          }
          harbor-upstream-frontend = {
            dns_san = ["harbor-upstream.example.internal"]
            oidc_client = {
              client_id = "harbor-upstream-infra"
            }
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
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
      trust_bundle_pem = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
      vault_downstream_pki_management_policies = {
        "oidc-admin" = "oidc-admin"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_harbor_upstream_frontend
  values = {
    outputs = {
      harbor_upstream_endpoint = { fqdn = "harbor-upstream.example.internal" }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_cilium_hubble
  values = {
    outputs = {
      talos_cluster = {
        hostonly_addresses = { "00" = "172.16.129.200" }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_cilium_hubble
  values = {
    outputs = {
      hubble_ui = {
        hostname = "hubble.cilium-hubble.example.internal"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_keycloak_oidc
  values = {
    outputs = {
      keycloak_issuer_url = "https://keycloak.example.internal/realms/infra-company"
      vault_redirect_uris = ["https://vault.example.internal/ui/vault/auth/oidc/oidc/callback"]
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
}

run "consolidated_platform_oidc_security_contracts" {
  command = plan

  assert {
    condition     = harbor_config_auth.main.oidc_auto_onboard == false
    error_message = "Harbor OIDC must disable auto-onboarding for users without explicit role mapping."
  }

  assert {
    condition     = lookup(vault_jwt_auth_backend_role.keycloak_user.bound_claims, "roles", "") != ""
    error_message = "Vault OIDC role must explicitly restrict login via bound_claims.roles."
  }

  assert {
    condition     = vault_jwt_auth_backend.keycloak.oidc_client_secret_wo_version >= 1
    error_message = "Vault OIDC backend must use write-only client secret."
  }

  assert {
    condition     = kubernetes_manifest.hubble_ui_oidc_secret.manifest.kind == "ExternalSecret" && kubernetes_manifest.hubble_ui_route.manifest.kind == "HTTPRoute" && kubernetes_manifest.hubble_ui_oidc_secret.manifest.spec.data[0].remoteRef.key == "example-owner/keycloak/frontend/oidc-client/hubble-ui" && kubernetes_manifest.hubble_ui_oidc_secret.manifest.spec.data[1].remoteRef.key == "example-owner/keycloak/frontend/oidc-client/hubble-ui" && kubernetes_manifest.hubble_ui_oidc_secret.manifest.spec.data[2].remoteRef.key == "example-owner/cilium/hubble/addon/hubble-ui"
    error_message = "Hubble UI OIDC must read client credentials from oidc-client/hubble-ui, cookie_secret from addon/hubble-ui, and expose HTTPRoute with official oauth2-proxy chart."
  }

  assert {
    condition     = anytrue([for c in kubernetes_manifest.hubble_ui_oidc_secret.wait[0].condition : c.type == "Ready" && c.status == "True"])
    error_message = "hubble_ui_oidc_secret must wait for condition Ready=True before helm_chart_oauth2_proxy starts."
  }
}
