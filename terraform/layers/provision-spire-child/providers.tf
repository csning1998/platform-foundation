
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "3.2.1"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.0.2"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    talos = {
      source  = "siderolabs/talos"
      version = "0.11.0"
    }
  }
  backend "http" {
    lock_method    = "POST"
    unlock_method  = "DELETE"
    retry_wait_min = 5
  }
}

provider "vault" {
  alias        = "downstream"
  address      = local.state.security_vault_downstream_tenants.vault_downstream_url
  ca_cert_file = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path

  # The JWT-SVID arrives through TERRAFORM_VAULT_AUTH_JWT from platform terraform and is excluded from the state.
  auth_login_jwt {
    mount = local.terraform_operator.auth_mount
    role  = local.terraform_operator.role_name
  }
  skip_child_token = true
}

provider "kubernetes" {
  host                   = local.spire_child_api_server_connection.host
  cluster_ca_certificate = local.spire_child_api_server_connection.ca_cert
  client_certificate     = local.spire_child_api_server_connection.client_certificate
  client_key             = local.spire_child_api_server_connection.client_key
}

provider "helm" {
  kubernetes = {
    host                   = local.spire_child_api_server_connection.host
    cluster_ca_certificate = local.spire_child_api_server_connection.ca_cert
    client_certificate     = local.spire_child_api_server_connection.client_certificate
    client_key             = local.spire_child_api_server_connection.client_key
  }
}
