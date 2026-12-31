
terraform {
  required_providers {
    minio = {
      source  = "aminueza/minio"
      version = "3.12.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "5.13.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "2.9.1"
    }
  }
}
