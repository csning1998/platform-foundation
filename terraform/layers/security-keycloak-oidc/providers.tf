
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    keycloak = {
      source  = "keycloak/keycloak"
      version = "5.7.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.6.3"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "3.2.1"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.0.2"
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

provider "keycloak" {
  client_id           = "admin-cli"
  username            = local.keycloak_admin_user
  password            = local.keycloak_admin_password
  url                 = local.keycloak_frontend_url
  root_ca_certificate = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
  initial_login       = false
}

# The provider remains unconfigured on the VM runtime. The layer declares Kubernetes objects for the Talos runtime alone.
provider "kubernetes" {
  host                   = local.keycloak_api_server_connection.host
  cluster_ca_certificate = local.keycloak_api_server_connection.ca_cert
  client_certificate     = local.keycloak_api_server_connection.client_certificate
  client_key             = local.keycloak_api_server_connection.client_key
}

provider "helm" {
  kubernetes = {
    host                   = local.keycloak_api_server_connection.host
    cluster_ca_certificate = local.keycloak_api_server_connection.ca_cert
    client_certificate     = local.keycloak_api_server_connection.client_certificate
    client_key             = local.keycloak_api_server_connection.client_key
  }
}
