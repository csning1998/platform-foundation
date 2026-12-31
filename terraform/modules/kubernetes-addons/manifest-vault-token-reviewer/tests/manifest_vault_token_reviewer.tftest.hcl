mock_provider "kubernetes" {}
mock_provider "vault" {}

variables {
  api_server_connection = {
    host    = "https://192.0.2.10:6443"
    ca_cert = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
  }
  token_review_config = {
    auth_path = "example-owner-app-frontend-service-account-token-provider"
    delegator_subjects = [
      {
        name      = "example-cluster-issuer"
        namespace = "cert-manager"
      },
      {
        name      = "example-external-secrets"
        namespace = "external-secrets"
      }
    ]
  }
}

run "binds_client_subjects_without_static_reviewer_token" {
  command = apply

  assert {
    condition     = length(kubernetes_cluster_role_binding_v1.delegator) == 2
    error_message = "Expected one auth-delegator binding per configured client ServiceAccount."
  }

  assert {
    condition     = vault_kubernetes_auth_backend_config.config.token_reviewer_jwt == null
    error_message = "token_reviewer_jwt must remain omitted so clients authenticate TokenReview with their own JWT."
  }

  assert {
    condition     = vault_kubernetes_auth_backend_config.config.disable_local_ca_jwt == true
    error_message = "disable_local_ca_jwt must be true to prevent Vault from sending its own pod ServiceAccount JWT to remote TokenReview endpoints."
  }

  assert {
    condition     = length(kubernetes_service_account_v1.vault_reviewer) == 0 && length(kubernetes_secret_v1.vault_reviewer_token) == 0
    error_message = "Legacy reviewer ServiceAccount and token Secret must stay omitted when delegator_subjects are configured."
  }

  assert {
    condition     = output.auth_config.auth_path == "example-owner-app-frontend-service-account-token-provider"
    error_message = "auth_config.auth_path must echo configured mount path."
  }
}

run "legacy_reviewer_shim_configures_token_reviewer_jwt" {
  command = apply

  variables {
    token_review_config = {}
    vault_auth_path     = "example-legacy-auth"
    reviewer_service_account = {
      namespace = "cert-manager"
    }
  }

  override_resource {
    target = kubernetes_secret_v1.vault_reviewer_token
    values = {
      data = {
        token = "example-legacy-reviewer-jwt"
      }
    }
  }

  assert {
    condition     = length(kubernetes_service_account_v1.vault_reviewer) == 1 && length(kubernetes_secret_v1.vault_reviewer_token) == 1
    error_message = "Legacy reviewer_service_account callers with empty delegator_subjects must retain the legacy reviewer ServiceAccount and token Secret."
  }

  assert {
    condition     = length(kubernetes_cluster_role_binding_v1.delegator) == 1
    error_message = "Legacy reviewer shim must bind system:auth-delegator for the legacy reviewer ServiceAccount."
  }

  assert {
    condition     = vault_kubernetes_auth_backend_config.config.token_reviewer_jwt == "example-legacy-reviewer-jwt"
    error_message = "Legacy reviewer_service_account callers with empty delegator_subjects must keep token_reviewer_jwt populated from the legacy reviewer ServiceAccount token Secret."
  }

  assert {
    condition     = vault_kubernetes_auth_backend_config.config.disable_local_ca_jwt == true
    error_message = "disable_local_ca_jwt must remain true."
  }
}

run "auth_config_waits_for_delegator_bindings" {
  command = plan

  assert {
    condition     = vault_kubernetes_auth_backend_config.config.backend != "" && can(regex("resource \"vault_kubernetes_auth_backend_config\" \"config\"\\s*\\{[^}]*depends_on\\s*=\\s*\\[[^\\]]*kubernetes_cluster_role_binding_v1\\.delegator", file("resources.tf")))
    error_message = "vault_kubernetes_auth_backend_config.config must declare depends_on = [kubernetes_cluster_role_binding_v1.delegator] to make callers wait for RBAC delegation."
  }
}
