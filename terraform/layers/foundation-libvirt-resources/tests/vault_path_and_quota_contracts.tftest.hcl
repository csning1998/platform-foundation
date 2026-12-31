mock_provider "vault" {}
mock_provider "libvirt" {}

override_data {
  target = data.vault_generic_secret.registry_platform_network_allocation
  values = {
    data = {
      domain_suffix        = "homelab-infra.dev"
      bastion_publish_cidr = "172.16.0.0/24"
      stage_domains        = "[\"production.homelab-infra.dev\"]"
      network_cidr         = "172.16.0.0/16"
      pod_network_cidr     = "10.64.0.0/10"
      service_network_cidr = "10.128.0.0/10"
      network_baseline = jsonencode({
        global_mac_prefix  = "52:54:00"
        global_mtu         = 1450
        global_mss         = 1360
        host_vip_offset    = 250
        node_exporter_port = 9100
        cidr_subnet_bits   = 8
        cidr_nat_offset    = 124
        cidr_index_max     = 248
      })
    }
  }
}

variables {
  foundation_identity = {
    owner_code      = "platform-foundation"
    repository_name = "platform-foundation"
  }
  external_owner_quotas = {}
  service_catalog = {
    "harbor-upstream" = {
      owner = "devops"
      stage = "production"
      components = {
        "frontend" = {
          provider       = "kvm"
          runtime        = "docker"
          os_disk_format = "qcow2"
          cidr_index     = 128
          tags           = ["self-managed-lb"]
          ip_range       = { start_ip = 200, end_ip = 200 }
          ssh            = { enabled = true, username = "operator" }
          ports = {
            "https" = { frontend_port = 443, backend_port = 443 }
          }
        }
      }
    }
    "cilium" = {
      owner = "devops"
      stage = "production"
      components = {
        "hubble" = {
          provider       = "kvm"
          runtime        = "talos"
          os_disk_format = "raw"
          cidr_index     = 129
          ip_range       = { start_ip = 200, end_ip = 200 }
          ssh            = { enabled = false }
          ports = {
            "apid"       = { frontend_port = 50000, backend_port = 50000 }
            "kubernetes" = { frontend_port = 6443, backend_port = 6443 }
          }
        }
      }
    }
    "keycloak" = {
      owner = "secops"
      stage = "production"
      components = {
        "frontend" = {
          provider       = "kvm"
          runtime        = "docker"
          os_disk_format = "qcow2"
          cidr_index     = 130
          ip_range       = { start_ip = 200, end_ip = 200 }
          ssh            = { enabled = true, username = "operator" }
          ports = {
            "https" = { frontend_port = 443, backend_port = 8080 }
          }
        }
      }
    }
  }
}

run "addon_paths_match_kv_leaf_hyphen_contract" {
  command = plan

  assert {
    condition     = output.foundation_vault_path.addon_paths["hubble_ui"] == "${output.foundation_vault_path.kv_paths["cilium"]["hubble"].addon}-hubble-ui"
    error_message = "foundation_vault_path.addon_paths must use the documented addon-<name> leaf format."
  }
}

run "foundation_vault_path_retains_project_code_alias" {
  command = plan

  assert {
    condition     = output.foundation_vault_path.project_code == output.foundation_vault_path.owner_code
    error_message = "foundation_vault_path must retain project_code as a transitional alias of owner_code."
  }
}

run "rejects_colliding_external_owner_quota_in_blocking_validation" {
  command = plan

  variables {
    external_owner_quotas = {
      "opgitlab" = {
        services   = ["harbor-upstream"]
        cidr_index = { first = 128, last = 130 }
      }
    }
  }

  expect_failures = [
    var.external_owner_quotas,
  ]
}

run "rejects_external_owner_quota_at_cidr_nat_offset_boundary" {
  command = plan

  variables {
    external_owner_quotas = {
      "opgitlab" = {
        services   = ["gitlab"]
        cidr_index = { first = 124, last = 125 }
      }
    }
  }

  expect_failures = [
    var.external_owner_quotas,
  ]
}
