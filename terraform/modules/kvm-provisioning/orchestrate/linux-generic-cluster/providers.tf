
terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.9.0"
    }
    sshclient = {
      source  = "csning1998/sshclient"
      version = "0.2.0"
    }
  }
}
