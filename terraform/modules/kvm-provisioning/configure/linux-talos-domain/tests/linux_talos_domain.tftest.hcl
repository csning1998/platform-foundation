mock_provider "libvirt" {}

variables {
  create_networks = false
  talos_iso_path  = "/var/lib/libvirt/images/example-metal-amd64.iso"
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
