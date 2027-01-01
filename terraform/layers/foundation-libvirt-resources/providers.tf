
terraform {
  required_version = "~> 1.17.0"
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.9.7"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    sshclient = {
      source  = "csning1998/sshclient"
      version = "0.2.0"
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

# Vault Proxy replaces request tokens for this layer; child token creation remains disabled.
provider "vault" {
  skip_child_token = true
}

provider "sshclient" {}
