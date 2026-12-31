
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.9.0"
    }
  }
  backend "http" {
    lock_method    = "POST"
    unlock_method  = "DELETE"
    retry_wait_min = 5
  }
}

# .envrc routes VAULT_ADDR to the Vault Proxy for pki-intermediate-vault-downstream signing.
provider "vault" {
  alias            = "bastion"
  skip_child_token = true
}

# Authenticates the Downstream administrator operator with its SPIRE Parent JWT-SVID.
provider "vault" {
  alias        = "downstream"
  address      = local.downstream_vault.endpoint
  ca_cert_file = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.ca_cert_path

  # Receives the JWT-SVID via TERRAFORM_VAULT_AUTH_JWT to keep tokens out of state.
  auth_login_jwt {
    mount = local.terraform_operator.auth_mount
    role  = local.terraform_operator.role_name
  }
  skip_child_token = true
}
