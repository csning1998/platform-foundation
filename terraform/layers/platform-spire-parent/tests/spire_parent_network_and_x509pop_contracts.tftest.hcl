mock_provider "vault" {}
mock_provider "libvirt" {}

override_module {
  target = module.establish_platform_spire_parent_generic_cluster
}

override_module {
  target = module.terraform_layer_context
  outputs = {
    primary = {
      fqdn = "spire.production.homelab-infra.dev"
      identity = {
        cluster_name = "platform-foundation-spire-parent"
        stage        = "production"
      }
      context = {
        pki_key = "platform-foundation-spire-parent"
      }
      network = {
        node_ips = ["172.16.125.200"]
      }
      network_config = {
        service_vip_config = {
          vip = "172.16.125.250"
          ports = {
            api  = { frontend_port = 8081 }
            oidc = { frontend_port = 8443 }
          }
        }
      }
    }
    network = {
      global_mss         = 1360
      node_exporter_port = 9100
      infrastructure_map = {}
    }
    compute = {
      node_identities      = {}
      topology_cluster     = {}
      guest_vm_credentials = { username = "operator" }
    }
  }
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_vault_path = {
        owner_code = "platform-foundation"
      }
      foundation_paths = {
        ansible_root = "/tmp/ansible"
        scripts_root = "/tmp/scripts"
      }
      foundation_bastion_network = {
        network_name = "vault-bastion-publish"
        reserved_addresses = {
          components = {
            "platform-foundation-spire-parent" = ["172.16.0.10/24"]
          }
        }
      }
      foundation_network_global = {
        network_baseline = {
          global_mac_prefix  = "52:54:00"
          global_mtu         = 1450
          global_mss         = 1360
          host_vip_offset    = 250
          node_exporter_port = 9100
          cidr_subnet_bits   = 8
          cidr_nat_offset    = 124
          cidr_index_max     = 248
          cidr_block         = "172.16.0.0/16"
        }
      }
      foundation_pki = {
        map = {
          "platform-foundation-spire-parent" = {
            dns_san = ["spire.production.homelab-infra.dev"]
            ou      = ["secops"]
          }
        }
      }
      foundation_storage = {
        infrastructure = {}
      }
      foundation_ssh = {
        usernames          = { "platform-foundation-spire-parent" = "operator" }
        config_paths       = { "platform-foundation-spire-parent" = "/tmp/ssh_config" }
        identity_key_paths = { "platform-foundation-spire-parent" = "/tmp/id_ed25519" }
        public_key_paths   = { "platform-foundation-spire-parent" = "/tmp/id_ed25519.pub" }
      }
      foundation_topology = {
        kubernetes_native_runtimes = ["talos"]
        identity = {
          "spire" = {
            "parent" = {
              cluster_name     = "platform-foundation-spire-parent"
              node_name_prefix = "spire-parent"
              service          = "spire"
              component        = "parent"
              owner            = "secops"
              stage            = "production"
              project_code     = "platform-foundation"
              fqdn             = "spire.production.homelab-infra.dev"
              pki_key          = "platform-foundation-spire-parent"
            }
          }
        }
        network = {
          "spire" = {
            "parent" = {
              vip          = "172.16.125.250"
              cidr         = "172.16.125.0/24"
              gateway      = "172.16.125.1"
              prefix       = 24
              pod_cidr     = null
              service_cidr = null
            }
          }
        }
        infrastructure = {
          "platform-foundation-spire-parent" = {
            runtime = "baremetal"
            network = {
              nat = {
                name        = "spire-parent-nat"
                bridge_name = "virbr125n"
                gateway     = "172.16.1.1"
                cidr        = "172.16.1.0/24"
                mtu         = 1450
              }
              hostonly = {
                name        = "spire-parent-hostonly"
                bridge_name = "virbr125h"
                gateway     = "172.16.125.1"
                cidr        = "172.16.125.0/24"
                prefix      = 24
                mtu         = 1450
              }
            }
            service_vip_config = {
              vip  = "172.16.125.250"
              tags = []
              ports = {
                "api"  = { frontend_port = 8081, backend_port = 8081 }
                "oidc" = { frontend_port = 8443, backend_port = 8443 }
              }
            }
            backend_servers = [{ name = "spire-parent-node-00", ip = "172.16.125.200" }]
          }
        }
      }
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_bastion
  values = {
    data = {
      vault = jsonencode({
        endpoint             = "https://vault.bastion.invalid:8200"
        approle_auth_mount   = "approle"
        listener_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nLISTENERCA\n-----END CERTIFICATE-----\n"
      })
      pki = jsonencode({
        trust_anchors = {
          "root-1" = "-----BEGIN CERTIFICATE-----\nROOTCA\n-----END CERTIFICATE-----\n"
        }
        constrained_intermediates = {
          "pki-intermediate-spire" = {
            mount_path        = "pki-intermediate-spire"
            assignable_policy = "spire-signer"
            root_ca_id        = "root-1"
            issuer_certs = {
              "root-1" = "-----BEGIN CERTIFICATE-----\nSPIRECA\n-----END CERTIFICATE-----\n"
            }
          }
          "pki-leaf-platform" = {
            mount_path = "pki-leaf-platform"
            root_ca_id = "root-1"
            issuer_certs = {
              "root-1" = "-----BEGIN CERTIFICATE-----\nPLATFORMCA\n-----END CERTIFICATE-----\n"
            }
          }
          "pki-leaf-spire-workstation" = {
            mount_path = "pki-leaf-spire-workstation"
            root_ca_id = "root-1"
            issuer_certs = {
              "root-1" = "-----BEGIN CERTIFICATE-----\nWORKSTATIONCA\n-----END CERTIFICATE-----\n"
            }
          }
        }
      })
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_platform_network_allocation
  values = {
    data = {
      stage_domains = jsonencode(["production.homelab-infra.dev"])
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.invalid/api/v4/projects/1/terraform/state"
  image_config = {
    distro  = "ubuntu"
    version = "26.04"
    service = "spire-parent"
  }
  service_config = {
    "parent" = {
      catalog = { service = "spire", component = "parent" }
      primary = true
      nodes = {
        "00" = {
          ip_suffix      = 200
          vcpu           = 2
          ram_size       = 2048
          extra_networks = { "host-telemetry-scrape" = "172.16.155.10/24" }
        }
      }
    }
  }
}

run "pins_x509pop_ca_bundle_to_workstation_intermediate_only" {
  command = plan

  variables {
    service_config = {
      "parent" = {
        catalog = { service = "spire", component = "parent" }
        primary = true
        nodes = {
          "00" = {
            ip_suffix = 200
            vcpu      = 2
            ram_size  = 2048
          }
        }
      }
    }
  }

  assert {
    condition     = !strcontains(local.bastion_pki_workstation_ca_pem, "ROOTCA") && strcontains(local.bastion_pki_workstation_ca_pem, "WORKSTATIONCA")
    error_message = "x509pop CA bundle must contain only pki-leaf-spire-workstation and exclude the shared Bastion root CA."
  }
}

run "preserves_bastion_network_when_additional_extra_networks_declared" {
  command = plan

  assert {
    condition     = contains(vault_approle_auth_backend_role.spire_parent_upstream_authority.token_bound_cidrs, "172.16.0.10/32")
    error_message = "Primary node must retain the reserved Bastion network address even when other extra_networks entries are declared."
  }
}
