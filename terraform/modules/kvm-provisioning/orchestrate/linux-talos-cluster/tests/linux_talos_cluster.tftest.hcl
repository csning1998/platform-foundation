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
    secureboot         = true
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

run "renders_secureboot_installer_mtu_and_luks2_volume_encryption" {
  command = plan

  assert {
    condition     = strcontains(join("\n", data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches), "factory.example.invalid/metal-installer-secureboot/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba:v1.13.8")
    error_message = "SecureBoot clusters must use installer-secureboot image."
  }

  assert {
    condition     = one([for p in data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches : yamldecode(p) if lookup(yamldecode(p), "kind", null) == "UserVolumeConfig"]).encryption.keys[0].lockToState == true
    error_message = "Encrypted user volume must set lockToState: true inside encryption.keys[0]."
  }

  assert {
    condition     = one([for p in data.talos_machine_configuration.this["example-owner-app-frontend-node-00"].config_patches : yamldecode(p) if lookup(yamldecode(p), "kind", null) == "LinkConfig"]).mtu == 1450
    error_message = "HostOnly LinkConfig must declare mtu matching hostonly bridge."
  }

  assert {
    condition     = contains(keys(module.linux_talos_domain.bootstrap_maintenance_address), "example-owner-app-frontend-node-00")
    error_message = "linux_talos_domain must expose scoped bootstrap_maintenance_address."
  }
}

run "allows_empty_inline_manifests_for_helm_bootstrap" {
  command = plan

  variables {
    bootstrap_config = {
      iso_path         = "./providers.tf"
      inline_manifests = {}
    }
    talos_config = {
      talos_version          = "v1.13.8"
      kubernetes_version     = "v1.36.5"
      secureboot             = true
      installer_registry     = "factory.example.invalid"
      skip_kubernetes_checks = true
    }
  }

  assert {
    condition     = length(var.bootstrap_config.inline_manifests) == 0 && data.talos_cluster_health.this.skip_kubernetes_checks == true
    error_message = "linux-talos-cluster must allow empty inline_manifests and set skip_kubernetes_checks = true when CNI and addons are installed via Helm."
  }
}

run "rejects_missing_cilium_inline_manifest_when_kubernetes_checks_enabled" {
  command = plan

  variables {
    bootstrap_config = {
      iso_path         = "./providers.tf"
      inline_manifests = {}
    }
  }

  expect_failures = [var.bootstrap_config]
}

run "accepts_deprecated_flat_bootstrap_shims_and_exposes_legacy_outputs" {
  command = plan

  variables {
    bootstrap_config = null
    talos_iso_path   = "./providers.tf"
    inline_manifests = {
      cilium = "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: kube-system\n"
    }
    platform_route_cidrs = ["172.16.0.0/16"]
    talos_config = {
      talos_version      = "v1.13.8"
      kubernetes_version = "v1.36.5"
    }
  }

  assert {
    condition     = output.bootstrap_node_key == output.topology.bootstrap_node_key && output.volume_mount_path == output.topology.volume_mount_path
    error_message = "Deprecated Expand-Contract outputs must mirror grouped topology outputs."
  }
}
