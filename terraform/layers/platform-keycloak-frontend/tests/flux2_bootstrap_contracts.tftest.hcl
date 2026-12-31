mock_provider "vault" {
  alias           = "downstream"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        username_puller = "robot$puller"
        password_puller = "mock-puller-password"  # gitleaks:allow
      }
    }
  }
}

mock_provider "libvirt" {}

mock_provider "helm" {
  mock_data "helm_template" {
    defaults = {
      manifest = "apiVersion: apps/v1\nkind: Deployment\nmetadata:\n  name: mock-workload\n"
    }
  }
}

mock_provider "http" {
  mock_data "http" {
    defaults = {
      response_body = ""
    }
  }
}

mock_provider "random" {}

override_module {
  target = module.establish_platform_keycloak_talos_cluster[0]
  outputs = {
    topology = {
      hostonly_addresses = { "00" = "172.16.130.200" }
      bootstrap_node_key = "00"
      volume_mount_path  = "/var/mnt/keycloak-data"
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
  target = module.credential_keycloak_talos[0]
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          keycloak = {
            frontend = {
              cluster_name      = "example-keycloak-frontend"
              stage             = "production"
              storage_pool_name = "example-pool"
              bridge_name_host  = "br130"
              bridge_name_nat   = "brnat130"
              node_name_prefix  = "example-keycloak-frontend-node"
              ansible_inventory = "inventory.yaml"
              ssh_config        = "ssh_config"
              groups = {
                primary = { node_name_prefix = "example-keycloak-frontend-node" }
              }
            }
          }
        }
        network = {
          keycloak = {
            frontend = {
              segment_key     = "keycloak-frontend"
              cidr_block      = "172.16.130.0/24"
              pod_cidr        = "10.244.130.0/24"
              service_cidr    = "10.96.130.0/24"
              nat_gateway     = "172.16.6.1"
              nat_cidr_block  = "172.16.6.0/24"
              nat_cidr_index  = 6
              interface_alias = "eth0"
              runtime         = "talos"
              mac_address     = "52:54:00:00:00:01"
              node_ips        = ["172.16.130.200"]
              vip             = "172.16.130.250"
              tags            = []
              ip_range        = { start_ip = 200, end_ip = 200 }
              nat_dhcp        = { start = "172.16.6.10", end = "172.16.6.20" }
              ports = {
                https = {
                  frontend_port            = 443
                  backend_port             = 443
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
          example-keycloak-frontend = {
            runtime = "talos"
            network = {
              hostonly = {
                name        = "example-net-130"
                bridge_name = "br130"
                cidr        = "172.16.130.0/24"
                gateway     = "172.16.130.1"
                mtu         = 1500
                prefix      = 24
              }
              nat = {
                name        = "example-nat-130"
                bridge_name = "brnat130"
                cidr        = "172.16.6.0/24"
                gateway     = "172.16.6.1"
                mtu         = 1500
                prefix      = 24
                stage       = "production"
                dhcp        = { start = "172.16.6.10", end = "172.16.6.20" }
              }
            }
            service_vip_config = {
              vip  = "172.16.130.250"
              tags = []
              ports = {
                https = {
                  frontend_port            = 443
                  backend_port             = 443
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = true
                  send_proxy_v2            = false
                }
              }
            }
            backend_servers = [{ ip = "172.16.130.200", name = "node-00" }]
          }
        }
        kubernetes_native_runtimes = ["talos", "rke2"]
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
        usernames          = { keycloak = "keycloak" }
        config_paths       = { example-keycloak-frontend = "/tmp/ssh_config" }
        identity_key_paths = { example-keycloak-frontend = "/tmp/id_ed25519" }
        public_key_paths   = { example-keycloak-frontend = "/tmp/id_ed25519.pub" }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          keycloak = {
            frontend = {
              app            = "example-owner/keycloak/frontend/app"
              cluster_config = "example-owner/keycloak/frontend/cluster"
            }
          }
          spire = {
            child = {
              join_token = "example-owner/spire/child/join-token"
            }
          }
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

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_service_vip  = "172.16.127.250"
      vault_downstream_url          = "https://172.16.127.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        keycloak = {
          frontend = {
            auth_mount              = "example-auth"
            role_name               = "example-role"
            wrapper_name            = "example-wrapper"
            cluster_issuer_policy   = "example-issuer-policy"
            external_secrets_policy = "example-es-policy"
          }
        }
      }
      vault_downstream_tenants = {
        registry_mount = "registry"
        tenant_login = {
          example-keycloak-frontend = {
            auth_mount = "example-auth"
            role_name  = "example-role"
            audience   = "example-aud"
          }
        }
      }
      spire_node_pki = {
        mount_path = "pki-spire-node"
      }
      foundation_pki = {
        map = {
          keycloak-frontend = {
            key         = "keycloak-frontend"
            ttl_stage   = "short"
            has_ingress = true
            dns_san     = ["keycloak.example.internal"]
            ou          = ["platform"]
            auth_config = { method = "jwt", path = "example-auth" }
          }
        }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          keycloak = {
            frontend = {
              app = "example-owner/keycloak/frontend/app"
            }
          }
          harbor-upstream = {
            frontend = {
              robot = "example-owner/harbor-upstream/frontend/robot"
            }
          }
          spire = {
            child = {
              join_token = "example-owner/spire/child/join-token"
            }
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_pki
  values = {
    outputs = {
      vault_downstream_pki_configuration = {
        path = "pki-intermediate"
        leaf_roles = {
          keycloak-frontend = {
            id              = "example-keycloak-frontend"
            name            = "example-keycloak-frontend"
            allowed_domains = ["keycloak.example.internal"]
          }
        }
      }
      vault_bastion_pki_trust_anchors = {
        path        = "variables.tf"
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
      vault_downstream_pki_issuer_cert_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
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
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_spire_child
  values = {
    outputs = {
      spire_child_agent_endpoint = {
        address = "172.16.126.200"
        port    = 8081
      }
      spire_child_api_server = {
        url          = "https://172.16.126.250:8443"
        ca_cert_b64  = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
        jwt_audience = "example-aud"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_harbor_upstream_frontend
  values = {
    outputs = {
      harbor_upstream_registry_mirror = {
        host             = "harbor.example.internal"
        service_vip      = "172.16.128.250"
        mirrors          = { "ghcr.io" = "github-container-registry-proxy" }
        chart_repository = "oci://harbor.example.internal/helm-charts"
      }
      harbor_upstream_flux_oci = {
        example-owner = {
          project_name = "flux-example-owner"
          project_url  = "oci://harbor.example.internal/flux-example-owner"
          public       = true
          pusher_robot = "robot$flux-example-owner+flux-pusher"
          services = {
            "keycloak/frontend" = "oci://harbor.example.internal/flux-example-owner/keycloak/frontend"
          }
        }
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  image_config = {
    distro          = "ubuntu"
    version         = "26.04"
    service         = "keycloak"
    service_version = "26.6.1"
  }
  service_config = {
    "keycloak" = {
      catalog      = { service = "keycloak", component = "frontend" }
      network_tier = "default"
      nodes = {
        "00" = { ip_suffix = 200, vcpu = 4, ram_size = 4096 }
      }
    }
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

run "renders_only_cilium_inline_manifest_in_layer_1" {
  command = plan

  assert {
    condition     = contains(keys(module.helm_chart_cilium[0].inline_manifests), "cilium") && length(module.establish_platform_keycloak_talos_cluster) == 1
    error_message = "platform-keycloak-frontend must embed only Cilium inline; operators and Flux2 reside in platform-keycloak-frontend-operators."
  }
}
