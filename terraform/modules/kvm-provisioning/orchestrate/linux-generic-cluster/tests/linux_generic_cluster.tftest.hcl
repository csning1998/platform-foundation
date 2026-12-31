mock_provider "local" {}
mock_provider "sshclient" {}
mock_provider "libvirt" {}
mock_provider "null" {}
mock_provider "tls" {}

variables {
  paths_config = {
    ansible_root = "/example/ansible"
    scripts_root = "/example/scripts"
    ssh_config   = "/example/.ssh/config"
  }

  cluster_identity = {
    cluster_name      = "example-owner-app-frontend"
    storage_pool_name = "example-pool"
    bridge_name_host  = "virbr-ho"
    bridge_name_nat   = "virbr-nat"
    node_name_prefix  = "example-owner-app-frontend-node"
    ansible_inventory = "/example/inventory.yaml"
    ssh_config        = "/example/.ssh/config"
  }

  node_identities = {
    app = {
      node_name_prefix = "example-owner-app-frontend-node"
    }
  }

  topology_cluster = {
    storage_pool_name = "example-pool"
    components = {
      app = {
        base_image_path = "/example/images/app-v1.qcow2"
        role            = "app"
        network_tier    = "default"
        nodes = {
          "00" = {
            ip_suffix = 10
            vcpu      = 2
            ram_size  = 4096
          }
        }
      }
    }
  }

  network_infrastructure_map = {
    default = {
      network = {
        nat = {
          name        = "example-nat"
          bridge_name = "virbr-nat"
          gateway     = "198.51.100.1"
          cidr        = "198.51.100.0/24"
          mtu         = 1450
        }
        hostonly = {
          name        = "example-ho"
          bridge_name = "virbr-ho"
          gateway     = "192.0.2.1"
          cidr        = "192.0.2.0/24"
          mtu         = 1450
        }
      }
      service_vip_config = {
        vip   = "192.0.2.250"
        ports = {}
      }
    }
  }

  credentials_system = {
    username             = "example-user"
    ssh_public_key_path  = "/example/id.pub"
    ssh_private_key_path = "/example/id"
  }

  vault_agent_identity = {
    vault_endpoint  = "https://vault.example.internal:8200"
    auth_role_name  = "example-owner-app-agent"
    role_name       = "example-owner-app-cert"
    ca_cert_b64     = "Q0E="
    issuer_cert_b64 = "SVNTVUVS"
    common_name     = "app.example.internal"
    auth_mount      = "jwt-spire-child"
    pki_mount       = "pki-owner-example-owner"
  }
}

run "emits_n3_vault_downstream_and_agent_extra_vars" {
  command = plan

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_url == "https://vault.example.internal:8200"
    error_message = "vault_downstream_url must map from vault_agent_identity.vault_endpoint."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_ca_cert_b64 == "Q0E="
    error_message = "vault_downstream_ca_cert_b64 must map from vault_agent_identity.ca_cert_b64."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_issuer_cert_b64 == "SVNTVUVS"
    error_message = "vault_downstream_issuer_cert_b64 must map from vault_agent_identity.issuer_cert_b64."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_agent_role_name == "example-owner-app-agent"
    error_message = "vault_agent_role_name must map from vault_agent_identity.auth_role_name."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_role_name == "example-owner-app-cert"
    error_message = "vault_downstream_role_name must map from vault_agent_identity.role_name."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_agent_common_name == "app.example.internal"
    error_message = "vault_agent_common_name must map from vault_agent_identity.common_name."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_auth_mount == "jwt-spire-child"
    error_message = "vault_downstream_auth_mount must map from vault_agent_identity.auth_mount."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_pki_mount == "pki-owner-example-owner"
    error_message = "vault_downstream_pki_mount must map from vault_agent_identity.pki_mount."
  }

  assert {
    condition     = !contains(keys(nonsensitive(output.ansible_extra_vars)), "vault_endpoint")
    error_message = "Legacy unprefixed vault_endpoint must not be emitted."
  }

  assert {
    condition     = !contains(keys(nonsensitive(output.ansible_extra_vars)), "vault_intermediate_ca_b64")
    error_message = "Legacy vault_intermediate_ca_b64 must not be emitted."
  }
}

run "accepts_deprecated_flat_paths_and_vault_identity_shims" {
  command = plan

  variables {
    paths_config         = null
    vault_agent_identity = null
    ansible_root_path    = "/example/ansible"
    scripts_root_path    = "/example/scripts"
    ssh_config_path      = "/example/.ssh/config"
    security_vault_agent_identity = {
      vault_endpoint = "https://vault.example.internal:8200"
      auth_role_name = "example-owner-app-agent"
      role_name      = "example-owner-app-cert"
      ca_cert_b64    = "Q0E="
      issuer_ca_b64  = "SVNTVUVS"
      common_name    = "app.example.internal"
      auth_path      = "jwt-spire-child"
      pki_mount_path = "pki-owner-example-owner"
    }
  }

  assert {
    condition     = output.ssh_config_file_path == "/example/.ssh/config" && output.ssh_config.file_path == "/example/.ssh/config"
    error_message = "Deprecated ssh_config_file_path and ssh_config.file_path must match shim ssh_config_path."
  }

  assert {
    condition     = nonsensitive(output.ansible_extra_vars).vault_downstream_issuer_cert_b64 == "SVNTVUVS" && nonsensitive(output.ansible_extra_vars).vault_downstream_auth_mount == "jwt-spire-child" && nonsensitive(output.ansible_extra_vars).vault_downstream_pki_mount == "pki-owner-example-owner"
    error_message = "Deprecated security_vault_agent_identity shim must map onto N-3 extra_vars."
  }
}
