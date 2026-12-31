mock_provider "libvirt" {}
mock_provider "talos" {}

variables {
  cluster_identity = {
    cluster_name      = "example-owner-app-frontend"
    node_name_prefix  = "example-owner-app-frontend-node"
    storage_pool_name = "example-pool"
  }
  cluster_network_map = {
    "example-owner-app-frontend" = {
      segment_key     = "app"
      cidr_block      = "192.0.2.0/24"
      pod_cidr        = "10.0.0.0/17"
      service_cidr    = "10.128.0.0/20"
      egress_cidr     = "192.0.2.0/24"
      nat_gateway     = "198.51.100.1"
      nat_cidr_block  = "198.51.100.0/24"
      nat_cidr_index  = 1
      interface_alias = "eth1"
      runtime         = "talos"
      mac_address     = "52:54:00:00:00:00"
      node_ips        = ["192.0.2.10"]
      vip             = "192.0.2.250"
      tags            = []
      ip_range = {
        start_ip = 10
        end_ip   = 10
      }
      nat_dhcp = {
        start = "198.51.100.10"
        end   = "198.51.100.20"
      }
      ports = {}
    }
  }
  network_infrastructure_map = {
    "example-owner-app-frontend" = {
      hostonly = {
        name        = "example-ho"
        bridge_name = "virbr-ho"
        gateway     = "192.0.2.1"
        prefix      = 24
        mtu         = 1450
      }
      nat = {
        name        = "example-nat"
        bridge_name = "virbr-nat"
        gateway     = "198.51.100.1"
        prefix      = 24
        mtu         = 1450
      }
    }
  }
  bootstrap_config = {
    iso_path = "./providers.tf"
    inline_manifests = {
      cilium = "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: kube-system\n"
    }
  }
  storage_infrastructure_map = {
    "example-owner-app-frontend-node-10-data" = {
      pool_name      = "example-pool"
      volume_name    = "example-data.raw"
      os_disk_format = "raw"
    }
  }
  node_config = {
    "00" = {
      ip_suffix = 10
      vcpu      = 2
      ram       = 4096
    }
  }
  talos_config = {
    talos_version      = "v1.13.8"
    kubernetes_version = "v1.36.5"
    secureboot         = false
    installer_registry = "factory.example.invalid"
  }
  volume_config = {
    name        = "data"
    volume_type = "disk"
    encryption = {
      provider      = "luks2"
      lock_to_state = true
    }
  }
}

run "places_lock_to_state_inside_encryption_keys_and_matches_secureboot" {
  command = plan

  assert {
    condition = (
      try(one([for p in data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches : yamldecode(p) if lookup(yamldecode(p), "kind", null) == "UserVolumeConfig"]).encryption.lockToState, null) == null &&
      try(one([for p in data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches : yamldecode(p) if lookup(yamldecode(p), "kind", null) == "UserVolumeConfig"]).encryption.keys[0].lockToState, null) == true
    )
    error_message = "Talos UserVolumeConfig must place lockToState inside encryption.keys[0] rather than encryption directly."
  }

  assert {
    condition     = one([for p in data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches : yamldecode(p) if lookup(yamldecode(p), "kind", null) == "UserVolumeConfig"]).encryption.keys[0].tpm.checkSecurebootStatusOnEnroll == false
    error_message = "checkSecurebootStatusOnEnroll must follow talos_config.secureboot."
  }
}

run "rejects_directory_volume_with_encryption" {
  command = plan

  variables {
    volume_config = {
      name        = "data"
      volume_type = "directory"
      encryption = {
        provider      = "luks2"
        lock_to_state = true
      }
    }
  }

  expect_failures = [var.volume_config]
}

run "rejects_more_than_three_control_plane_nodes" {
  command = plan

  variables {
    node_config = {
      "00" = { ip_suffix = 10, vcpu = 2, ram = 4096 }
      "01" = { ip_suffix = 11, vcpu = 2, ram = 4096 }
      "02" = { ip_suffix = 12, vcpu = 2, ram = 4096 }
      "03" = { ip_suffix = 13, vcpu = 2, ram = 4096 }
    }
  }

  expect_failures = [var.node_config]
}
