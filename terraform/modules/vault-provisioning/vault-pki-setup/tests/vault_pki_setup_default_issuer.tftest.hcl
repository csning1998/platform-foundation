mock_provider "vault" {
  alias = "issuing"
  mock_data "vault_pki_secret_backend_issuers" {
    defaults = {
      key_info = {
        "e401ad83-mldsa87-example" = "key-mldsa87"
        "e952713e-ec256-example"   = "key-ec256"
      }
    }
  }
}

mock_provider "vault" {
  alias = "signing"
}

variables {
  vault_config = {
    endpoint                     = "https://192.0.2.10:443"
    bastion_pki_inter_mount_path = "pki-intermediate-vault-downstream"
  }
  pki_settings = {
    intermediate_ca_common_name = "Example Intermediate CA"
    intermediate_dns_names      = ["vault.example.internal"]
  }
  pki_roles = {
    example_role = {
      name            = "example-role"
      auth_method     = "jwt"
      auth_path       = "example-auth"
      allowed_domains = ["vault.example.internal"]
      ou              = ["platform"]
      max_ttl         = 86400
      ttl             = 3600
    }
  }
  pki_engine_config = {
    path                      = "pki-intermediate"
    default_lease_ttl_seconds = 3600
    max_lease_ttl_seconds     = 86400
  }
}

run "default_issuer_pinned_to_ec_and_ignores_later_imports" {
  command = apply

  override_resource {
    target = vault_pki_secret_backend_intermediate_set_signed.pki_issuer_set
    values = {
      imported_issuers = ["e952713e-ec384-example"]
    }
  }

  assert {
    condition     = vault_pki_secret_backend_intermediate_cert_request.pki_issuer_csr.key_type == "ec" && vault_pki_secret_backend_intermediate_cert_request.pki_issuer_csr.key_bits == 384
    error_message = "Downstream intermediate CA CSR must use EC P-384 (key_type = ec, key_bits = 384)."
  }

  assert {
    condition     = vault_pki_secret_backend_role.pki_leaf_roles["example_role"].key_type == "ec" && vault_pki_secret_backend_role.pki_leaf_roles["example_role"].key_bits == 384
    error_message = "Downstream PKI leaf roles must use EC P-384 (key_type = ec, key_bits = 384)."
  }

  assert {
    condition     = vault_pki_secret_backend_config_issuers.pki_issuer_default.default_follows_latest_issuer == false
    error_message = "default_follows_latest_issuer must be false to stop secondary ML-DSA-87 imports from hijacking the default EC issuer."
  }

  assert {
    condition     = vault_pki_secret_backend_config_issuers.pki_issuer_default.default == "e952713e-ec384-example"
    error_message = "default issuer must pin to the EC issuer imported by pki_issuer_set rather than sorting across all key-bearing issuers."
  }
}
