mock_provider "vault" {
  alias           = "bastion"
  override_during = plan
}

mock_provider "libvirt" {}

mock_provider "helm" {
  mock_data "helm_template" {
    defaults = {
      manifest = "apiVersion: apps/v1\nkind: DaemonSet\nmetadata:\n  name: cilium\n"
    }
  }
}

mock_provider "local" {}

override_module {
  target = module.establish_platform_vault_talos_cluster[0]
  outputs = {
    topology = {
      hostonly_addresses = { "00" = "172.16.127.200" }
      bootstrap_node_key = "00"
      volume_mount_path  = "/var/mnt/vault-raft"
    }
    credentials = {
      client_configuration = {
        ca_certificate     = "QUFF"
        client_certificate = "QUFF"
        client_key         = "QUFF"
      }
      kubeconfig_raw = "apiVersion: v1\nkind: Config\n"
    }
  }
}

override_module {
  target = module.credential_vault_talos[0]
}

override_module {
  target = module.establish_platform_vault_generic_cluster[0]
  outputs = {
    ansible_inventory = {
      file_path = "/tmp/inventory-vault-downstream.yaml"
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_bastion
  values = {
    data = {
      vault = jsonencode({
        endpoint             = "https://172.16.126.10:8200"
        listener_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMOCK\n-----END CERTIFICATE-----\n"
      })
      pki = jsonencode({
        trust_anchors = {
          root = "-----BEGIN CERTIFICATE-----\nMOCK-ROOT\n-----END CERTIFICATE-----\n"
        }
        constrained_intermediates = {
          "pki-leaf-platform" = {
            mount_path        = "pki-leaf-platform"
            assignable_policy = "pki-platform-issuer"
            root_ca_id        = "root"
            issuer_certs = {
              root = "-----BEGIN CERTIFICATE-----\nMOCK-INT\n-----END CERTIFICATE-----\n"
            }
          }
        }
      })
      transit_unseal = jsonencode({
        mount_path = "transit-unseal"
        consumers = {
          "example-owner-vault-downstream" = {
            key_name    = "example-owner-vault-downstream"
            policy_name = "transit-unseal-example-owner-vault-downstream"
          }
        }
      })
    }
  }
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          "vault-downstream" = {
            frontend = {
              cluster_name      = "example-vault-downstream-frontend"
              stage             = "production"
              storage_pool_name = "example-pool"
              bridge_name_host  = "br127"
              bridge_name_nat   = "brnat127"
              node_name_prefix  = "example-vault-downstream-frontend-node"
              ansible_inventory = "inventory.yaml"
              ssh_config        = "ssh_config"
              groups = {
                primary = { node_name_prefix = "example-vault-downstream-frontend-node" }
              }
            }
          }
        }
        network = {
          "vault-downstream" = {
            frontend = {
              segment_key     = "vault-downstream-frontend"
              cidr_block      = "172.16.127.0/24"
              pod_cidr        = "10.244.127.0/24"
              service_cidr    = "10.96.127.0/24"
              nat_gateway     = "172.16.3.1"
              nat_cidr_block  = "172.16.3.0/24"
              nat_cidr_index  = 3
              interface_alias = "eth0"
              runtime         = "talos"
              mac_address     = "52:54:00:00:00:01"
              node_ips        = ["172.16.127.200"]
              vip             = "172.16.127.250"
              tags            = []
              ip_range        = { start_ip = 200, end_ip = 202 }
              nat_dhcp        = { start = "172.16.3.10", end = "172.16.3.20" }
              ports = {
                api = {
                  frontend_port            = 443
                  backend_port             = 8200
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = true
                  send_proxy_v2            = false
                }
              }
            }
          }
        }
        infrastructure = {
          example-vault-downstream-frontend = {
            runtime = "talos"
            network = {
              hostonly = {
                name        = "example-net-127"
                bridge_name = "br127"
                cidr        = "172.16.127.0/24"
                gateway     = "172.16.127.1"
                mtu         = 1500
                prefix      = 24
              }
              nat = {
                name        = "example-nat-127"
                bridge_name = "brnat127"
                cidr        = "172.16.3.0/24"
                gateway     = "172.16.3.1"
                mtu         = 1500
                prefix      = 24
                stage       = "production"
                dhcp        = { start = "172.16.3.10", end = "172.16.3.20" }
              }
            }
            service_vip_config = {
              vip  = "172.16.127.250"
              tags = []
              ports = {
                api = {
                  frontend_port            = 443
                  backend_port             = 8200
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = true
                  send_proxy_v2            = false
                }
              }
            }
            backend_servers = [{ ip = "172.16.127.200", name = "node-00" }]
          }
        }
        kubernetes_native_runtimes = ["talos", "rke2"]
      }
      foundation_pki = {
        map = {
          "vault-downstream-frontend" = {
            key         = "vault-downstream-frontend"
            ttl_stage   = "short"
            has_ingress = true
            dns_san     = ["vault.example.internal"]
            ou          = ["platform"]
            auth_config = { method = "jwt", path = "example-auth" }
          }
        }
      }
      foundation_network_global = {
        domain_suffix = "example.internal"
        network_baseline = {
          global_mss         = 1460
          global_mtu         = 1500
          node_exporter_port = 9100
        }
      }
      foundation_storage = {
        infrastructure = {}
      }
      foundation_ssh = {
        usernames          = { vault = "vault" }
        config_paths       = { example-vault-downstream-frontend = "/tmp/ssh_config" }
        identity_key_paths = { example-vault-downstream-frontend = "/tmp/id_ed25519" }
        public_key_paths   = { example-vault-downstream-frontend = "/tmp/id_ed25519.pub" }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          "vault-downstream" = {
            frontend = {
              cluster_config = "example-owner/vault-downstream/frontend/cluster-config"
              init           = "example-owner/vault-downstream/frontend/init"
            }
          }
        }
      }
      foundation_bastion_network = {
        network_name = "vault-bastion-publish"
        addresses = {
          example-vault-downstream-frontend = ["172.16.126.100/24"]
        }
      }
      foundation_paths = {
        packer_output = "/tmp/example-packer-output"
        ansible_root  = "/tmp/ansible"
        scripts_root  = "/tmp/scripts"
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  image_config = {
    distro          = "ubuntu"
    version         = "26.04"
    service         = "vault"
    service_version = "2.2.0"
  }
  service_config = {
    vault = {
      catalog      = { service = "vault-downstream", component = "frontend" }
      network_tier = "default"
      nodes = {
        "00" = { ip_suffix = 200, vcpu = 2, ram_size = 3072 }
      }
    }
  }
  pki_identity = {
    intermediate_ca_common_name = "Platform Infrastructure Intermediate CA"
    intermediate_mount_path     = "pki-intermediate"
  }
  talos_config = {
    talos_version      = "v1.15.0"
    kubernetes_version = "v1.36.5"
    installer_registry = "factory.talos.dev"
  }
  helm_chart_version = {
    cilium = "1.20.2"
  }
}

run "talos_runtime_embeds_only_cilium_inline" {
  command = plan

  assert {
    condition     = output.runtime.kubernetes_native == true && output.talos_cluster.enabled == true && output.generic_cluster.enabled == false
    error_message = "Talos runtime must enable talos_cluster and disable generic_cluster."
  }

  assert {
    condition     = keys(local.vault_downstream_chart_repository) == ["cilium"]
    error_message = "platform-vault-downstream-frontend must only declare Cilium in vault_downstream_chart_repository; cert-manager belongs in platform-vault-downstream-operators."
  }

  assert {
    condition     = contains(keys(module.helm_chart_cilium[0].inline_manifests), "cilium") && !contains(keys(module.helm_chart_cilium[0].inline_manifests), "cert-manager")
    error_message = "Talos inlineManifests must include Cilium only and omit cert-manager."
  }
}
