mock_provider "libvirt" {}
mock_provider "helm" {}
mock_provider "vault" {
  alias = "downstream"
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          spire = {
            child = {
              cluster_name      = "example-owner-spire-child"
              node_name_prefix  = "example-owner-spire-child-node"
              storage_pool_name = "example-pool"
            }
          }
        }
        network = {
          spire = {
            child = {
              segment_key     = "spire-child"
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
              node_ips        = ["192.0.2.200"]
              vip             = "192.0.2.250"
              tags            = []
              ip_range        = { start_ip = 200, end_ip = 200 }
              nat_dhcp        = { start = "198.51.100.10", end = "198.51.100.20" }
              ports           = {}
            }
          }
        }
        infrastructure = {
          "example-owner-spire-child" = {
            network = {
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
        }
      }
      foundation_network_global = {
        network_baseline = {
          global_mtu      = 1450
          host_vip_offset = 250
        }
      }
      foundation_paths = {
        packer_output = "./tests/fixtures/packer"
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          spire = {
            child = {
              cluster_config = "example-owner/spire/child/cluster-config"
            }
          }
        }
      }
      foundation_pki      = {}
      foundation_identity = {}
      foundation_ssh      = {}
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://192.0.2.240:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        spire = {
          child = {
            auth_mount = "example-auth"
            role_name  = "example-role"
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_spire_parent
  values = {
    outputs = {
      spire_agent_bootstrap = {
        trust_domain = "example.internal"
      }
      spire_oidc = {
        discovery_url         = "https://192.0.2.241:8443"
        discovery_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_pki
  values = {
    outputs = {
      vault_bastion_pki_trust_anchors = {
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  node_config = {
    "00" = { ip_suffix = 200, vcpu = 2, ram = 3072 }
  }
  talos_config = {
    talos_version      = "v1.15.0"
    kubernetes_version = "v1.36.5"
    installer_registry = "factory.example.invalid"
  }
  helm_chart_version = {
    cilium = "1.20.2"
  }
}

run "embeds_cilium_and_enforces_kubernetes_health_checks" {
  command = plan

  assert {
    condition     = module.establish_platform_spire_child_talos_cluster.topology.skip_kubernetes_checks == false && contains(keys(module.helm_chart_cilium.inline_manifests), "cilium")
    error_message = "platform-spire-child must embed Cilium and keep skip_kubernetes_checks = false so apiserver:6443 and node Ready are guaranteed before addons run."
  }
}

run "derives_spire_parent_operator_identity_from_owner_code" {
  command = plan

  assert {
    condition = (
      local.spire_parent_operator_sub == "spiffe://example.internal/example-owner/terraform-operator/spire/child" &&
      local.spire_parent_operator_group == "example-owner-spire-child-operator"
    )
    error_message = "spire_parent_operator_sub and spire_parent_operator_group must derive from foundation_vault_path.owner_code."
  }
}
