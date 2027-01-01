mock_provider "vault" {
  alias           = "downstream"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        keycloak_admin_user          = "admin"
        keycloak_admin_password      = "mock-password" # gitleaks:allow
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
        username_puller              = "robot$puller"
        password_puller              = "mock-pass" # gitleaks:allow
      }
    }
  }
}

mock_provider "keycloak" {}
mock_provider "random" {}
mock_provider "kubernetes" {}
mock_provider "helm" {}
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
        infrastructure = {
          example-keycloak-frontend = {
            service_vip_config = { vip = "172.16.130.250" }
          }
        }
      }
      foundation_vault_path = {
        kv_paths = {
          keycloak = {
            frontend = { cluster_config = "example-owner/keycloak/frontend/cluster" }
          }
        }
      }
      foundation_network_global = {
        domain_suffix = "example.internal"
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
        keycloak = {
          frontend = {
            auth_mount = "example-auth"
            role_name  = "example-role"
          }
        }
      }
      foundation_vault_path = {
        owner_code            = "example-owner"
        oidc_client_base_path = "example-owner/oidc/clients"
        kv_paths = {
          keycloak = {
            frontend = { app = "example-owner/keycloak/frontend/app" }
          }
          harbor-upstream = {
            frontend = { robot = "example-owner/harbor-upstream/frontend/robot" }
          }
        }
      }
      foundation_pki = {
        map = {
          keycloak-frontend = {
            dns_san     = ["keycloak.example.internal"]
            oidc_client = null
          }
          vault-downstream-frontend = {
            dns_san     = ["vault.example.internal"]
            oidc_client = null
          }
          cilium-hubble = {
            dns_san     = ["cilium-hubble.example.internal"]
            oidc_client = null
          }
          harbor-upstream-frontend = {
            dns_san = ["harbor-upstream.example.internal"]
            oidc_client = {
              client_id     = "harbor-upstream-infra"
              name          = "Harbor Upstream"
              redirect_path = "/c/oidc/callback"
            }
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_credentials
  values = {
    outputs = {
      credential_paths = {
        keycloak_oidc_users = {
          mount = "secret"
          path  = "example-owner/keycloak/frontend/oidc-users"
        }
      }
    }
  }
}

override_data {
  target = data.vault_kv_secret_v2.oidc_user_initial_passwords
  values = {
    data = {
      "E0001" = "synthetic-vault-generated-password"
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
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_keycloak_frontend
  values = {
    outputs = {
      runtime = {
        kubernetes_native = false
      }
      talos_cluster = {
        external_secrets   = null
        cluster_issuer     = null
        hostonly_addresses = {}
      }
      generic_cluster = {
        node_exporter_targets = {}
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_keycloak_frontend_operators
  values = {
    outputs = {
      flux                = null
      flux_bootstrap      = null
      required_crds_ready = {}
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  client_role_grants          = {}
  oidc_users                  = {}
  keycloak_groups = {
    engineering = {
      description = "Engineering Organization"
      attributes  = { type = "org", sync_to_gitlab = "true" }
    }
    infra = {
      parent      = "engineering"
      description = "Infrastructure Team"
      attributes  = { type = "team" }
    }
  }
}

run "keycloak_organizations_opgitlab_clients_and_wo_secrets" {
  command = plan

  assert {
    condition     = keycloak_realm.infra_realm.organizations_enabled == true
    error_message = "Keycloak realm must enable organizations_enabled."
  }

  assert {
    condition     = contains(keys(local.oidc_clients_all), "gitlab-infra") && contains(keys(local.oidc_clients_all), "harbor-infra") && contains(keys(local.oidc_clients_all), "gitlab-minio-infra") && contains(keys(local.oidc_clients_all), "harbor-minio-infra")
    error_message = "security-keycloak-oidc must declare all four on-premise-gitlab OIDC clients."
  }

  assert {
    condition     = startswith(vault_kv_secret_v2.oidc_clients["gitlab-infra"].name, "opgitlab/")
    error_message = "on-premise-gitlab OIDC client secrets must be written under the opgitlab tenant prefix."
  }

  assert {
    condition     = vault_kv_secret_v2.oidc_clients["gitlab-infra"].data_json == null && vault_kv_secret_v2.oidc_clients["gitlab-infra"].data_json_wo_version >= 1
    error_message = "OIDC client secrets must use write-only data_json_wo rather than state-persisted data_json."
  }

  assert {
    condition     = length(output.vault_redirect_uris) > 0
    error_message = "Output must be renamed to vault_redirect_uris."
  }
}

run "oidc_users_use_generated_wo_initial_passwords" {
  command = plan

  variables {
    oidc_users = {
      "E0001" = {
        username   = "example-user"
        email      = "example-user@example.internal"
        first_name = "Example"
        last_name  = "User"
        groups     = ["infra"]
      }
    }
  }

  assert {
    condition     = keycloak_user.users["E0001"].initial_password[0].temporary == true
    error_message = "Keycloak user initial_password must set temporary = true to force rotation on first login."
  }

  assert {
    condition     = startswith(data.vault_kv_secret_v2.oidc_user_initial_passwords[0].name, "example-owner/keycloak/frontend/oidc-users")
    error_message = "Initial user passwords must be read from the credentials layer Vault KV path."
  }
}

run "keycloak_enforces_admin_mfa_and_audit_events" {
  command = plan

  variables {
    client_role_grants = {
      vault_frontend = {
        admin = ["infra"]
      }
      harbor-upstream-frontend = {
        admin = ["infra"]
      }
    }
  }

  assert {
    condition     = keycloak_realm_events.audit.events_enabled == true && keycloak_realm_events.audit.admin_events_enabled == true && keycloak_realm_events.audit.admin_events_details_enabled == true
    error_message = "Realm must enable user login and admin event auditing for break-glass accountability."
  }

  assert {
    condition     = keycloak_authentication_bindings.realm_flows.browser_flow == "browser-admin-mfa" && keycloak_authentication_execution_config.browser_condition_mfa_role.config["condUserRole"] == "mfa-required"
    error_message = "Browser authentication flow must enforce conditional OTP for the mfa-required realm role."
  }

  assert {
    condition     = contains(local.mfa_admin_groups, "infra") && keycloak_required_action.configure_totp.enabled == true
    error_message = "Groups granted Vault or Harbor admin roles must inherit mfa-required with CONFIGURE_TOTP enabled."
  }

  assert {
    condition     = keycloak_role.break_glass.name == "break-glass"
    error_message = "Realm must declare the break-glass role explicitly for auditable emergency access."
  }

  assert {
    condition     = keycloak_group_roles.grants["infra"].exhaustive == false && keycloak_group_roles.mfa_required["infra"].exhaustive == false
    error_message = "keycloak_group_roles.grants and mfa_required must both set exhaustive = false to prevent wiping mfa-required on shared groups."
  }
}

run "wires_core_v1_write_only_flux_pull_secret_when_day0_flux_enabled" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_keycloak_frontend
    values = {
      outputs = {
        runtime = {
          kubernetes_native = true
        }
        talos_cluster = {
          external_secrets = {
            kv_mount_path   = "secret"
            kv_paths        = ["example-owner/keycloak/frontend/app"]
            role_name       = "keycloak-es"
            policy_name     = "keycloak-es"
            namespace       = "external-secrets"
            service_account = "external-secrets"
          }
          cluster_issuer = {
            name            = "platform-cluster-issuer"
            role_name       = "keycloak-frontend"
            vault_role_name = "keycloak-frontend"
            policy_name     = "keycloak-issuer"
            namespace       = "cert-manager"
            service_account = "cert-manager"
            auth_path       = "keycloak-frontend"
            pki_mount_path  = "pki-intermediate"
            issue_path      = "pki-intermediate/sign/keycloak-frontend"
          }
          hostonly_addresses = { "00" = "172.16.130.200" }
          volume_mount_path  = "/var/mnt/keycloak-data"
        }
        generic_cluster = {
          node_exporter_targets = null
        }
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.platform_keycloak_frontend_operators
    values = {
      outputs = {
        required_crds_ready = {
          "certificates.cert-manager.io"               = true
          "clusterissuers.cert-manager.io"             = true
          "clustersecretstores.external-secrets.io"    = true
          "externalsecrets.external-secrets.io"        = true
          "ocirepositories.source.toolkit.fluxcd.io"   = true
          "helmrepositories.source.toolkit.fluxcd.io"  = true
          "kustomizations.kustomize.toolkit.fluxcd.io" = true
        }
        flux_bootstrap = {
          namespace            = "flux-system"
          repository_name      = "keycloak-frontend-manifests"
          oci_url              = "oci://harbor.example.internal/flux-example-owner/keycloak/frontend"
          artifact_tag         = "v1"
          interval             = "5m"
          auth_secret_name     = "harbor-upstream-oci-auth"
          helm_repository_name = "harbor-upstream-charts"
          helm_repository_url  = "oci://harbor.example.internal/helm-charts"
          cluster_vars_name    = "cluster-vars"
          ca_secret_name       = "oci-registry-ca"
          ca_cert_pem          = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
          cluster_vars = {
            CLUSTER_NAME      = "example-keycloak-frontend"
            OWNER_CODE        = "example-owner"
            VAULT_URL         = "https://172.16.127.250:443"
            HARBOR_HOST       = "harbor.example.internal"
            KEYCLOAK_HOSTNAME = "keycloak.example.internal"
          }
          kustomizations = {
            operators = {
              path          = "./operators"
              prune         = true
              common_labels = { "platform.io/flux-unit" = "operators" }
              depends_on    = []
            }
            workloads = {
              path          = "./workloads"
              prune         = true
              common_labels = { "platform.io/flux-unit" = "workloads" }
              depends_on    = ["operators"]
            }
          }
        }
        flux = {
          host                = "harbor.example.internal"
          chart_repository    = "oci://harbor.example.internal/helm-charts"
          manifest_repository = "oci://harbor.example.internal/flux-example-owner/keycloak/frontend"
          version             = "2.20.0"
          namespace           = "flux-system"
          enabled_controllers = ["helm-controller", "kustomize-controller", "source-controller"]
        }
      }
    }
  }

  override_data {
    target = data.kubernetes_config_map_v1.root_ca[0]
    values = {
      data = {
        "ca.crt" = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
      }
    }
  }

  assert {
    condition     = local.flux_auth_enabled == true && kubernetes_secret_v1.flux_harbor_auth[0].type == "kubernetes.io/dockerconfigjson" && kubernetes_secret_v1.flux_harbor_auth[0].data_wo_revision == 1
    error_message = "security-keycloak-oidc must provision the core v1 dockerconfigjson pull Secret via write-only data_wo."
  }

  assert {
    condition     = can(regex("resource\\s+\"kubernetes_manifest\"\\s+\"downstream_vault_store\"\\s*\\{[^{]*depends_on\\s*=\\s*\\[[^\\]]*module\\.manifest_vault_token_reviewer", file("${path.module}/trust.tf")))
    error_message = "downstream_vault_store must depend on module.manifest_vault_token_reviewer to prevent ExternalSecret races."
  }

  assert {
    condition     = output.flux_pull_secret.namespace == "flux-system" && output.flux_pull_secret.auth_secret_name == "harbor-upstream-oci-auth" && output.flux_pull_secret.auth_secret_revision == 1
    error_message = "flux_pull_secret output must report the write-only pull Secret coordinates."
  }

  assert {
    condition     = kubernetes_config_map_v1.flux_cluster_vars[0].metadata[0].name == "cluster-vars" && kubernetes_secret_v1.flux_oci_ca[0].metadata[0].name == "oci-registry-ca"
    error_message = "security-keycloak-oidc must provision cluster-vars ConfigMap and oci-registry-ca Secret before Flux reconciliation."
  }

  assert {
    condition     = kubernetes_manifest.flux_oci_repository[0].manifest.kind == "OCIRepository" && kubernetes_manifest.flux_helm_repository[0].manifest.kind == "HelmRepository" && length(keys(kubernetes_manifest.flux_kustomization)) == 2
    error_message = "security-keycloak-oidc must reconcile OCIRepository, HelmRepository, and both Kustomization resources via kubernetes_manifest after Layer 2 CRDs are Established."
  }

  assert {
    condition     = kubernetes_manifest.flux_helm_repository[0].manifest.spec.secretRef.name == "harbor-upstream-oci-auth" && kubernetes_manifest.flux_kustomization["workloads"].manifest.spec.dependsOn[0].name == "operators"
    error_message = "HelmRepository must reference the Harbor pull Secret and workloads Kustomization must depend on operators."
  }
}

run "keycloak_groups_allow_destroy_and_users_ignore_required_actions_drift" {
  command = apply

  variables {
    oidc_users = {
      "E0001" = {
        username   = "example-user"
        email      = "example-user@example.internal"
        first_name = "Example"
        last_name  = "User"
        groups     = ["infra"]
      }
    }
  }

  assert {
    condition     = !can(regex("prevent_destroy\\s*=\\s*true", file("${path.module}/resources.tf")))
    error_message = "security-keycloak-oidc/resources.tf must not set prevent_destroy = true on groups so full destroy-rebuild succeeds."
  }

  assert {
    condition     = can(regex("resource\\s+\"keycloak_user\"\\s+\"users\"[\\s\\S]*?ignore_changes\\s*=\\s*\\[[^\\]]*required_actions", file("${path.module}/resources.tf")))
    error_message = "keycloak_user.users must ignore required_actions changes to avoid UPDATE_PASSWORD drift."
  }
}

run "organizations_derive_unique_domains_and_gate_empty_initial_passwords" {
  command = plan

  variables {
    oidc_users = {}
    oidc_client_secret_config = {
      secret_revision = 2
    }
    keycloak_groups = {
      "org-a" = {
        parent     = null
        attributes = { type = "org" }
      }
      "org-b" = {
        parent     = null
        attributes = { type = "org" }
      }
    }
  }

  assert {
    condition     = one(keycloak_organization.organizations["org-a"].domain).name != one(keycloak_organization.organizations["org-b"].domain).name
    error_message = "Multiple keycloak_organization resources must derive unique domain names."
  }

  assert {
    condition     = length(data.vault_kv_secret_v2.oidc_user_initial_passwords) == 0
    error_message = "oidc_user_initial_passwords data source must not be read when var.oidc_users is empty."
  }

  assert {
    condition     = vault_kv_secret_v2.oidc_clients["vault_frontend"].data_json_wo_version == 2
    error_message = "vault_kv_secret_v2.oidc_clients must propagate oidc_client_secret_config.secret_revision to data_json_wo_version."
  }
}
