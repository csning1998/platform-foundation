mock_provider "vault" {}

run "accepts_grouped_object_inputs_and_exposes_grouped_output" {
  command = plan

  variables {
    auth_config = {
      backend_path = "jwt-spire"
      role_name    = "example-role"
      spiffe_id    = "spiffe://example.internal/workload/app"
      audience     = "vault"
    }
    token_config = {
      policies = ["example-policy"]
      ttl      = 1800
      max_ttl  = 3600
    }
  }

  assert {
    condition     = vault_jwt_auth_backend_role.this.role_name == "example-role"
    error_message = "Expected grouped auth_config inputs to configure role_name."
  }

  assert {
    condition     = output.jwt_auth_role.role_name == "example-role"
    error_message = "Expected jwt_auth_role.role_name output."
  }

  assert {
    condition     = output.role_name == "example-role"
    error_message = "Expected transitional role_name output shim."
  }
}

run "accepts_deprecated_flat_inputs_via_expand_contract_shims" {
  command = plan

  variables {
    auth_backend_path = "jwt-spire"
    auth_role_name    = "legacy-role"
    spiffe_id         = "spiffe://example.internal/workload/legacy"
    audience          = "vault"
    token_policies    = ["legacy-policy"]
    token_ttl         = 900
    token_max_ttl     = 1800
  }

  assert {
    condition     = vault_jwt_auth_backend_role.this.role_name == "legacy-role"
    error_message = "Expected deprecated flat inputs to configure role_name."
  }

  assert {
    condition     = output.role_name == "legacy-role"
    error_message = "Expected transitional role_name output shim."
  }
}
