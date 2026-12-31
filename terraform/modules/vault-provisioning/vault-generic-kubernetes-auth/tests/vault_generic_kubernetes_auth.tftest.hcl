mock_provider "vault" {}

variables {
  cluster_name = "example-owner-app-frontend"
  pki_config = {
    mount_path           = "pki-leaf-example"
    role_allowed_domains = ["example.invalid"]
  }
}

run "creates_primary_and_secondary_issuer_roles_on_same_mount" {
  command = plan

  variables {
    secondary_issuer_config = {
      cluster_issuer_name  = "example-mesh-issuer"
      service_account_name = "example-mesh-issuer"
      namespace            = "cert-manager"
      auth_role_name       = "example-owner-app-frontend-mesh"
      pki_mount_path       = "pki-mesh-example"
      pki_role_name        = "example-owner-app-frontend-mesh"
    }
  }

  assert {
    condition     = output.cluster_issuer.auth_path == "example-owner-app-frontend-service-account-token-provider"
    error_message = "Primary issuer auth_path must follow cluster naming."
  }

  assert {
    condition     = output.secondary_issuer.auth_path == output.cluster_issuer.auth_path
    error_message = "Secondary issuer must share the primary auth mount."
  }

  assert {
    condition     = output.secondary_issuer.auth_role_name == "example-owner-app-frontend-mesh"
    error_message = "Secondary issuer role must match configured auth_role_name."
  }

  assert {
    condition     = length(vault_policy.secondary_issuer) == 1
    error_message = "Module must create secondary issuer policy when issuer_policy_name is null."
  }
}

run "omits_secondary_issuer_when_null" {
  command = plan

  assert {
    condition     = output.secondary_issuer == null
    error_message = "secondary_issuer output must be null when unconfigured."
  }

  assert {
    condition     = length(vault_kubernetes_auth_backend_role.secondary_issuer) == 0
    error_message = "Module must not create secondary role when unconfigured."
  }
}
