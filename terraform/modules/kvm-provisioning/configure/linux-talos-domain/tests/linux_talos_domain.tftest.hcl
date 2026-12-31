mock_provider "libvirt" {}

variables {
  domain_config = {
    create_networks = false
    talos_iso_path  = "/var/lib/libvirt/images/example-metal-amd64.iso"
  }
  network_infrastructure = {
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
  talos_cluster_service_segments = []
  talos_cluster_vm_config = {
    storage_pool_name = "example-pool"
    nodes = {
      "example-owner-app-frontend-00" = {
        vcpu = 2
        ram  = 4096
        interfaces = [
          { network_name = "example-nat", mac = "52:54:00:00:00:01" },
          { network_name = "example-ho", mac = "52:54:00:00:00:02", addresses = ["192.0.2.10/24"] }
        ]
      }
    }
  }
}

run "configures_secureboot_and_vtpm" {
  command = plan

  variables {
    node_trust_config = {
      enable_secure_boot = true
      enable_vtpm        = true
      swtpm_secret_uuid  = "00000000-0000-4000-8000-000000000001"
    }
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].os.firmware == "efi"
    error_message = "SecureBoot requires os.firmware = efi."
  }

  assert {
    condition     = length(libvirt_domain.nodes["example-owner-app-frontend-00"].os.firmware_info.features) == 2
    error_message = "SecureBoot must configure secure-boot and enrolled-keys firmware features."
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].os.type_machine == "q35"
    error_message = "SecureBoot requires os.type_machine = q35 for OVMF SecureBoot firmware descriptors."
  }

  assert {
    condition     = try(libvirt_domain.nodes["example-owner-app-frontend-00"].features.smm.state, null) == "on"
    error_message = "SecureBoot requires features.smm.state = on."
  }

  assert {
    condition     = try(libvirt_domain.nodes["example-owner-app-frontend-00"].features.acpi, false) == true
    error_message = "SecureBoot requires features.acpi = true on q35 machines."
  }

  assert {
    condition     = try(libvirt_domain.nodes["example-owner-app-frontend-00"].features.apic, null) != null
    error_message = "SecureBoot requires features.apic on q35 machines."
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].devices.tpms[0].model == "tpm-crb"
    error_message = "vTPM model must be tpm-crb."
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].devices.tpms[0].backend.emulator.version == "2.0"
    error_message = "vTPM emulator version must be 2.0."
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].devices.tpms[0].backend.emulator.persistent_state == "yes"
    error_message = "vTPM persistent_state must be yes."
  }

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].devices.tpms[0].backend.emulator.encryption.secret == "00000000-0000-4000-8000-000000000001"
    error_message = "vTPM encryption secret must match swtpm_secret_uuid."
  }
}

run "defaults_preserve_non_secureboot_domain" {
  command = plan

  assert {
    condition     = libvirt_domain.nodes["example-owner-app-frontend-00"].os.firmware == null
    error_message = "Default node_trust_config must leave os.firmware unset."
  }
}

run "splits_maintenance_address_lookups_for_three_node_cluster" {
  command = plan

  variables {
    talos_cluster_vm_config = {
      storage_pool_name = "example-pool"
      nodes = {
        "example-owner-app-frontend-00" = {
          vcpu = 2
          ram  = 4096
          interfaces = [
            { network_name = "example-nat", mac = "52:54:00:00:00:01" },
            { network_name = "example-ho", mac = "52:54:00:00:00:02", addresses = ["192.0.2.10/24"] }
          ]
        }
        "example-owner-app-frontend-01" = {
          vcpu = 2
          ram  = 4096
          interfaces = [
            { network_name = "example-nat", mac = "52:54:00:00:00:03" },
            { network_name = "example-ho", mac = "52:54:00:00:00:04", addresses = ["192.0.2.11/24"] }
          ]
        }
        "example-owner-app-frontend-02" = {
          vcpu = 2
          ram  = 4096
          interfaces = [
            { network_name = "example-nat", mac = "52:54:00:00:00:05" },
            { network_name = "example-ho", mac = "52:54:00:00:00:06", addresses = ["192.0.2.12/24"] }
          ]
        }
      }
    }
  }

  assert {
    condition     = contains(keys(data.libvirt_domain_interface_addresses.bootstrap), "example-owner-app-frontend-00")
    error_message = "bootstrap interface lookup must contain only node-00."
  }

  assert {
    condition     = contains(keys(data.libvirt_domain_interface_addresses.secondary_0), "example-owner-app-frontend-01")
    error_message = "secondary_0 interface lookup must contain only node-01."
  }

  assert {
    condition     = contains(keys(data.libvirt_domain_interface_addresses.nodes), "example-owner-app-frontend-02") && length(data.libvirt_domain_interface_addresses.nodes) == 1
    error_message = "nodes interface lookup must contain only remaining nodes from index 2 onward."
  }
}

run "bootstrap_domain_for_os_disk_replace_check" {
  command = apply

  plan_options {
    target = [
      libvirt_volume.talos_iso,
      libvirt_volume.os_disk["example-owner-app-frontend-00"],
      libvirt_domain.nodes["example-owner-app-frontend-00"],
    ]
  }
}

run "replacing_os_disk_replaces_domain" {
  command = apply

  plan_options {
    target = [
      libvirt_volume.talos_iso,
      libvirt_volume.os_disk["example-owner-app-frontend-00"],
      libvirt_domain.nodes["example-owner-app-frontend-00"],
    ]
    replace = [libvirt_volume.os_disk["example-owner-app-frontend-00"]]
  }

  assert {
    condition     = output.domain_ids["example-owner-app-frontend-00"] != run.bootstrap_domain_for_os_disk_replace_check.domain_ids["example-owner-app-frontend-00"]
    error_message = "Replacing os_disk must also replace libvirt_domain so QEMU never keeps running on a deleted inode."
  }
}

run "bootstrap_domain_for_node_trust_replace_check" {
  command = apply

  plan_options {
    target = [
      libvirt_volume.talos_iso,
      libvirt_volume.os_disk["example-owner-app-frontend-00"],
      libvirt_domain.nodes["example-owner-app-frontend-00"],
    ]
  }
}

run "changing_node_trust_config_replaces_domain" {
  command = apply

  variables {
    node_trust_config = {
      enable_secure_boot = false
      enable_vtpm        = true
      swtpm_secret_uuid  = "00000000-0000-4000-8000-000000000002"
    }
  }

  plan_options {
    target = [
      libvirt_volume.talos_iso,
      libvirt_volume.os_disk["example-owner-app-frontend-00"],
      libvirt_domain.nodes["example-owner-app-frontend-00"],
    ]
  }

  assert {
    condition     = output.domain_ids["example-owner-app-frontend-00"] != run.bootstrap_domain_for_node_trust_replace_check.domain_ids["example-owner-app-frontend-00"]
    error_message = "Changing node_trust_config must replace libvirt_domain because lifecycle.ignore_changes suppresses devices.tpms updates."
  }
}
