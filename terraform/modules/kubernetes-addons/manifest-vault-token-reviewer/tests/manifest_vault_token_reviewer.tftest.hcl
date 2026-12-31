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
    condition     = output.auth_config.auth_path == "example-owner-app-frontend-service-account-token-provider"
    error_message = "auth_config.auth_path must echo configured mount path."
  }
}
