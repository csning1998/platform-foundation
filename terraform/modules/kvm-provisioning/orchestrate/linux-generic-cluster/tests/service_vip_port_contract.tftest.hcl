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
        vip = "192.0.2.250"
        ports = {
          https = {
            frontend_port = 443
            protocol      = "tcp"
          }
        }
      }
    }
  }

  credentials_system = {
    username             = "example-user"
    ssh_public_key_path  = "/example/id.pub"
    ssh_private_key_path = "/example/id"
  }
}

run "accepts_haproxy_compatible_service_vip_port_without_backend_port" {
  command = plan

  assert {
    condition     = output.ssh_config.file_path == "/example/.ssh/config"
    error_message = "linux-generic-cluster must accept optional backend_port and protocol matching haproxy-tier."
  }
}
