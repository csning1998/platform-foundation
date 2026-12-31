
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    harbor = {
      source  = "goharbor/harbor"
      version = "3.12.5"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
    time = {
      source  = "hashicorp/time"
      version = "0.13.1"
    }
  }
  backend "http" {
    lock_method    = "POST"
    unlock_method  = "DELETE"
    retry_wait_min = 5
  }
}

# Downstream Provider, authenticated as the local Terraform operator through its SPIRE JWT-SVID
provider "vault" {
  alias        = "downstream"
  address      = local.vault_downstream_url
  ca_cert_file = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path

  # The JWT-SVID arrives through TERRAFORM_VAULT_AUTH_JWT from platform terraform and is excluded from the state.
  auth_login_jwt {
    mount = local.terraform_operator.auth_mount
    role  = local.terraform_operator.role_name
  }
  skip_child_token = true
}

provider "harbor" {
  url      = "https://${local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn}"
  username = "admin"
  password = ephemeral.vault_kv_secret_v2.harbor_upstream.data["harbor_upstream_admin_password"]
}
