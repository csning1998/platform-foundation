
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

# Child token creation stays skipped because Vault Proxy replaces request tokens for this Bastion-less layer.
provider "vault" {
  alias            = "bastion"
  skip_child_token = true
}
