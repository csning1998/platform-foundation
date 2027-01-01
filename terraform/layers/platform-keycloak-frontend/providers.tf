
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.9.7"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.0.2"
    }
  }
  backend "http" {
    lock_method    = "POST"
    unlock_method  = "DELETE"
    retry_wait_min = 5
  }
}

provider "libvirt" {
  uri = "qemu:///system?socket=/var/run/libvirt/virtqemud-sock"
}

# Authenticates as this component's Terraform operator via SPIRE JWT-SVID.
provider "vault" {
  alias        = "downstream"
  address      = local.vault_downstream_url
  ca_cert_file = local.vault_pki_cert_path

  # auth_login_jwt reads the JWT-SVID from TERRAFORM_VAULT_AUTH_JWT to keep tokens out of state.
  auth_login_jwt {
    mount = local.terraform_operator.auth_mount
    role  = local.terraform_operator.role_name
  }
  skip_child_token = true
}

# This provider depends on the Downstream PKI bundle in the host trust store since the Helm OCI client lacks a CA option.
provider "helm" {
  registries = [
    {
      url      = "oci://${local.harbor_registry_mirror.host}"
      username = ephemeral.vault_kv_secret_v2.harbor_upstream_robot.data["username_puller"]
      password = ephemeral.vault_kv_secret_v2.harbor_upstream_robot.data["password_puller"]
    }
  ]
}
