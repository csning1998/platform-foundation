terraform {
  required_version = "~> 1.17.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.0.2"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "3.2.1"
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
  address      = local.state.security_vault_downstream_tenants.vault_downstream_url
  ca_cert_file = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path

  # auth_login_jwt reads the JWT-SVID from TERRAFORM_VAULT_AUTH_JWT to keep tokens out of state.
  auth_login_jwt {
    mount = local.terraform_operator.auth_mount
    role  = local.terraform_operator.role_name
  }
  skip_child_token = true
}

# Relies on the Downstream PKI bundle in the host trust store since the Helm OCI client lacks a CA option.
provider "helm" {
  kubernetes = {
    host                   = local.cilium_hubble_api_server_connection.host
    cluster_ca_certificate = local.cilium_hubble_api_server_connection.ca_cert
    client_certificate     = local.cilium_hubble_api_server_connection.client_certificate
    client_key             = local.cilium_hubble_api_server_connection.client_key
  }
  registries = [
    {
      url      = local.harbor_oci_registry_url
      username = ephemeral.vault_kv_secret_v2.harbor_upstream_robot.data["username_puller"]
      password = ephemeral.vault_kv_secret_v2.harbor_upstream_robot.data["password_puller"]
    }
  ]
}

provider "kubernetes" {
  host                   = local.cilium_hubble_api_server_connection.host
  cluster_ca_certificate = local.cilium_hubble_api_server_connection.ca_cert
  client_certificate     = local.cilium_hubble_api_server_connection.client_certificate
  client_key             = local.cilium_hubble_api_server_connection.client_key
}
