mock_provider "vault" {
  alias = "downstream"
}

mock_provider "libvirt" {}
mock_provider "http" {}
mock_provider "local" {}
mock_provider "tls" {}
mock_provider "helm" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          harbor-upstream = {
            frontend = {
              cluster_name      = "example-harbor-upstream-frontend"
              stage             = "example"
              storage_pool_name = "example-pool"
              bridge_name_host  = "virbr128"
              bridge_name_nat   = "virbr4"
              node_name_prefix  = "example-harbor-upstream-frontend-node-"
              ansible_inventory = "inv-example"
              ssh_config        = "ssh-example"
              groups = {
                rke2 = { node_name_prefix = "example-harbor-upstream-frontend-node-" }
              }
            }
          }
        }
        network = {
          harbor-upstream = {
            frontend = {
              segment_key     = "harbor-upstream-frontend"
              cidr_block      = "172.16.128.0/24"
              pod_cidr        = "10.64.0.0/16"
              service_cidr    = "10.128.0.0/16"
              nat_gateway     = "172.16.4.1"
              nat_cidr_block  = "172.16.4.0/24"
              nat_cidr_index  = 4
              interface_alias = "v_harbor"
              runtime         = "rke2"
              mac_address     = "52:54:00:00:10:00"
              node_ips        = ["172.16.128.200"]
              vip             = "172.16.128.250"
              tags            = []
              ip_range        = { start_ip = 200, end_ip = 205 }
              nat_dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
              ports = {
                api-server = {
                  frontend_port            = 6443
                  backend_port             = 6443
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = false
                  send_proxy_v2            = false
                }
                https = {
                  frontend_port            = 443
                  backend_port             = 443
                  health_check_type        = "http"
                  health_check_http_path   = "/api/v2.0/health"
                  health_check_http_expect = "200"
                  health_check_ssl         = true
                  send_proxy_v2            = false
                }
                metrics = {
                  frontend_port            = 9090
                  backend_port             = 9090
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = false
                  send_proxy_v2            = false
                }
              }
            }
          }
        }
        infrastructure = {
          example-harbor-upstream-frontend = {
            runtime         = "rke2"
            backend_servers = [{ ip = "172.16.128.200", name = "node-00" }]
            network = {
              hostonly = {
                bridge_name = "virbr128"
                cidr        = "172.16.128.0/24"
                gateway     = "172.16.128.1"
                mtu         = 1450
                name        = "example-harbor-upstream-frontend"
                prefix      = 24
              }
              nat = {
                bridge_name = "virbr4"
                cidr        = "172.16.4.0/24"
                gateway     = "172.16.4.1"
                mtu         = 1450
                name        = "example-harbor-upstream-frontend-nat"
                prefix      = 24
                stage       = "example"
                dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
              }
            }
            service_vip_config = {
              vip  = "172.16.128.250"
              tags = []
              ports = {
                https = {
                  frontend_port            = 443
                  backend_port             = 443
                  health_check_type        = "http"
                  health_check_http_path   = "/api/v2.0/health"
                  health_check_http_expect = "200"
                  health_check_ssl         = true
                  send_proxy_v2            = false
                }
                metrics = {
                  frontend_port            = 9090
                  backend_port             = 9090
                  health_check_type        = "tcp"
                  health_check_http_path   = ""
                  health_check_http_expect = ""
                  health_check_ssl         = false
                  send_proxy_v2            = false
                }
              }
            }
          }
        }
      }
      foundation_network_global = {
        domain_suffix    = "example.internal"
        network_baseline = { global_mtu = 1450, global_mss = 1360, node_exporter_port = 9100 }
      }
      foundation_pki = {
        map = {
          harbor-upstream-frontend = {
            key         = "harbor-upstream-frontend"
            ttl_stage   = "example"
            has_ingress = false
            dns_san     = ["harbor-upstream.example.internal"]
            ou          = ["platform"]
            auth_config = { method = "jwt", path = "example-auth" }
          }
        }
      }
      foundation_storage = {
        infrastructure = {}
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          harbor-upstream = {
            frontend = {
              app            = "example-owner/harbor-upstream/frontend/app"
              cluster_config = "example-owner/harbor-upstream/frontend/cluster-config"
            }
          }
          spire = {
            child = {
              join_token = "example-owner/spire/child/join-token"
            }
          }
        }
      }
      foundation_bastion_network = {
        network_name = "vault-bastion-publish"
        addresses = {
          example-harbor-upstream-frontend = ["172.16.0.11/24"]
        }
      }
      foundation_ssh = {
        usernames          = { example-harbor-upstream-frontend = "harboradmin" }
        config_paths       = { example-harbor-upstream-frontend = "variables.tf" }
        identity_key_paths = { example-harbor-upstream-frontend = "variables.tf" }
        public_key_paths   = { example-harbor-upstream-frontend = "variables.tf" }
      }
      foundation_paths = {
        ansible_root  = "/tmp/ansible"
        scripts_root  = "/tmp/scripts"
        packer_output = "/tmp/packer"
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
          harbor-upstream-frontend = {
            id              = "harbor-upstream-frontend"
            name            = "harbor-upstream-frontend"
            allowed_domains = ["harbor-upstream.example.internal"]
          }
        }
      }
      vault_bastion_pki_trust_anchors = {
        path        = "variables.tf"
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
      vault_downstream_pki_issuer_cert_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://172.16.127.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_service_vip  = "172.16.127.250"
      spire_node_pki                = { mount_path = "pki-spire-node" }
      vault_downstream_operators = {
        harbor-upstream = {
          frontend = {
            auth_mount   = "example-auth"
            role_name    = "example-role"
            wrapper_name = "example-wrapper"
          }
        }
      }
      vault_downstream_tenants = {
        tenant_login = {
          example-harbor-upstream-frontend = {
            auth_mount = "example-tenant-auth"
            role_name  = "example-tenant-role"
            audience   = "vault"
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_spire_child
  values = {
    outputs = {
      spire_child_agent_endpoint = {
        address = "172.16.126.252"
        port    = 443
      }
      spire_child_api_server = {
        url          = "https://172.16.126.250:6443"
        ca_cert_b64  = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
        jwt_audience = "example-spire-child"
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  image_config = {
    distro          = "rocky"
    version         = "9.9"
    service         = "rke2"
    service_version = "1.37.4-rke2r1"
  }
  service_config = {
    harbor_upstream = {
      catalog      = { service = "harbor-upstream", component = "frontend" }
      role         = "rke2"
      network_tier = "default"
      nodes = {
        "00" = {
          ip_suffix = 200
          vcpu      = 2
          ram_size  = 4096
        }
      }
    }
  }
  helm_chart_version = null
}

run "rke2_runtime_uses_rocky_rke2_no_self_mirror_and_bastion_table" {
  command = plan

  assert {
    condition     = output.runtime.name == "rke2" && output.runtime.kubernetes_native == true
    error_message = "RKE2 runtime must expose runtime = { name = \"rke2\", kubernetes_native = true }."
  }

  assert {
    condition     = lookup(local.ansible_template_vars, "platform_rke2_registry_host", null) == ""
    error_message = "Harbor Upstream RKE2 must leave platform_rke2_registry_host empty to avoid circular self-mirroring before Harbor starts."
  }

  assert {
    condition     = contains(keys(local.bastion_network_nodes), "00")
    error_message = "Harbor Upstream must derive Bastion publish addresses from foundation_bastion_network (B-3)."
  }

  assert {
    condition     = output.rke2_cluster.enabled == true && output.talos_cluster.enabled == false
    error_message = "RKE2 runtime must enable rke2_cluster and disable talos_cluster."
  }

  assert {
    condition     = length(lookup(local.ansible_template_vars, "platform_rke2_node_cidrs", [])) > 0
    error_message = "Harbor Upstream RKE2 must supply non-empty platform_rke2_node_cidrs required by platform_rke2."
  }

  assert {
    condition     = length(lookup(local.ansible_template_vars, "platform_rke2_client_cidrs", [])) > 0
    error_message = "Harbor Upstream RKE2 must supply non-empty platform_rke2_client_cidrs required by platform_rke2."
  }

  assert {
    condition     = trimspace(lookup(local.ansible_template_vars, "platform_rke2_vault_downstream_kv_path", "")) != ""
    error_message = "Harbor Upstream RKE2 must supply platform_rke2_vault_downstream_kv_path required by platform_rke2."
  }

  assert {
    condition     = endswith(output.rke2_cluster.kubeconfig_kv, "/infrastructure/kubeconfig/example-harbor-upstream-frontend")
    error_message = "rke2_cluster.kubeconfig_kv must match the Vault KV path uploaded by platform_rke2 F-kubeconfig.yaml."
  }

  assert {
    condition     = length(module.establish_platform_harbor_upstream_generic_cluster) == 1 && length(module.establish_platform_harbor_upstream_talos_cluster) == 0 && length(module.credential_harbor_upstream_talos) == 0
    error_message = "RKE2 runtime must enable generic_cluster and disable Talos modules."
  }

  assert {
    condition     = length(lookup(local.ansible_template_vars, "platform_rke2_bootstrap_helm_charts", [])) == 0
    error_message = "RKE2 runtime must not deploy cert-manager or external-secrets via fire-and-forget manifests; platform-harbor-upstream-operators owns them via helm_release."
  }
}

run "baremetal_runtime_preserves_docker_harbor_and_bootstrap_cert" {
  command = plan

  variables {
    image_config = {
      distro          = "ubuntu"
      version         = "26.04"
      service         = "harbor"
      service_version = "2.14.2"
    }
    service_config = {
      harbor_upstream = {
        catalog      = { service = "harbor-upstream", component = "frontend" }
        network_tier = "default"
        nodes = {
          "00" = {
            ip_suffix = 200
            vcpu      = 2
            ram_size  = 1536
          }
        }
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.foundation_libvirt_resources
    values = {
      outputs = {
        foundation_topology = {
          identity = {
            harbor-upstream = {
              frontend = {
                cluster_name      = "example-harbor-upstream-frontend"
                stage             = "example"
                storage_pool_name = "example-pool"
                bridge_name_host  = "virbr128"
                bridge_name_nat   = "virbr4"
                node_name_prefix  = "example-harbor-upstream-frontend-node-"
                ansible_inventory = "inv-example"
                ssh_config        = "ssh-example"
                groups = {
                  harbor = { node_name_prefix = "example-harbor-upstream-frontend-node-" }
                }
              }
            }
          }
          network = {
            harbor-upstream = {
              frontend = {
                segment_key     = "harbor-upstream-frontend"
                cidr_block      = "172.16.128.0/24"
                pod_cidr        = "10.64.0.0/16"
                service_cidr    = "10.128.0.0/16"
                nat_gateway     = "172.16.4.1"
                nat_cidr_block  = "172.16.4.0/24"
                nat_cidr_index  = 4
                interface_alias = "v_harbor"
                runtime         = "baremetal"
                mac_address     = "52:54:00:00:10:00"
                node_ips        = ["172.16.128.200"]
                vip             = "172.16.128.250"
                tags            = []
                ip_range        = { start_ip = 200, end_ip = 205 }
                nat_dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
          infrastructure = {
            example-harbor-upstream-frontend = {
              runtime         = "baremetal"
              backend_servers = [{ ip = "172.16.128.200", name = "node-00" }]
              network = {
                hostonly = {
                  bridge_name = "virbr128"
                  cidr        = "172.16.128.0/24"
                  gateway     = "172.16.128.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend"
                  prefix      = 24
                }
                nat = {
                  bridge_name = "virbr4"
                  cidr        = "172.16.4.0/24"
                  gateway     = "172.16.4.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend-nat"
                  prefix      = 24
                  stage       = "example"
                  dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                }
              }
              service_vip_config = {
                vip  = "172.16.128.250"
                tags = []
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
        }
        foundation_network_global = {
          domain_suffix    = "example.internal"
          network_baseline = { global_mtu = 1450, global_mss = 1360, node_exporter_port = 9100 }
        }
        foundation_pki = {
          map = {
            harbor-upstream-frontend = {
              key         = "harbor-upstream-frontend"
              ttl_stage   = "example"
              has_ingress = false
              dns_san     = ["harbor-upstream.example.internal"]
              ou          = ["platform"]
              auth_config = { method = "jwt", path = "example-auth" }
            }
          }
        }
        foundation_storage = {
          infrastructure = {}
        }
        foundation_vault_path = {
          owner_code = "example-owner"
          kv_paths = {
            harbor-upstream = {
              frontend = {
                app            = "example-owner/harbor-upstream/frontend/app"
                cluster_config = "example-owner/harbor-upstream/frontend/cluster-config"
              }
            }
            spire = {
              child = {
                join_token = "example-owner/spire/child/join-token"
              }
            }
          }
        }
        foundation_bastion_network = {
          network_name = "vault-bastion-publish"
          addresses = {
            example-harbor-upstream-frontend = ["172.16.0.11/24"]
          }
        }
        foundation_ssh = {
          usernames          = { example-harbor-upstream-frontend = "harboradmin" }
          config_paths       = { example-harbor-upstream-frontend = "variables.tf" }
          identity_key_paths = { example-harbor-upstream-frontend = "variables.tf" }
          public_key_paths   = { example-harbor-upstream-frontend = "variables.tf" }
        }
        foundation_paths = {
          ansible_root  = "/tmp/ansible"
          scripts_root  = "/tmp/scripts"
          packer_output = "/tmp/packer"
        }
      }
    }
  }

  assert {
    condition     = output.runtime.name == "baremetal" && output.runtime.kubernetes_native == false
    error_message = "Baremetal runtime must expose runtime = { name = \"baremetal\", kubernetes_native = false }."
  }

  assert {
    condition     = contains(keys(local.ansible_template_vars), "platform_harbor_upstream_listen_ip")
    error_message = "Baremetal runtime must preserve platform_harbor_upstream_* Docker Harbor template vars."
  }

  assert {
    condition     = local.downstream_pki_listener_bundle == null
    error_message = "Baremetal runtime must not store listener private keys in Terraform state; utils_vault_agent issues TLS certificates on the VM."
  }

  assert {
    condition     = length(module.establish_platform_harbor_upstream_generic_cluster) == 1 && length(module.establish_platform_harbor_upstream_talos_cluster) == 0 && length(module.credential_harbor_upstream_talos) == 0
    error_message = "Baremetal runtime must enable generic_cluster and disable Talos modules."
  }
}

run "talos_runtime_enables_talos_cluster_without_listener_cert_in_state" {
  command = plan

  variables {
    talos_config = {
      talos_version      = "v1.15.0"
      kubernetes_version = "v1.36.5"
      installer_registry = "factory.talos.dev"
    }
    helm_chart_version = {
      cilium = "1.20.2"
    }
  }

  override_data {
    target = data.terraform_remote_state.foundation_libvirt_resources
    values = {
      outputs = {
        foundation_topology = {
          identity = {
            harbor-upstream = {
              frontend = {
                cluster_name      = "example-harbor-upstream-frontend"
                stage             = "example"
                storage_pool_name = "example-pool"
                bridge_name_host  = "virbr128"
                bridge_name_nat   = "virbr4"
                node_name_prefix  = "example-harbor-upstream-frontend-node-"
                ansible_inventory = "inv-example"
                ssh_config        = "ssh-example"
                groups = {
                  talos = { node_name_prefix = "example-harbor-upstream-frontend-node-" }
                }
              }
            }
          }
          network = {
            harbor-upstream = {
              frontend = {
                segment_key     = "harbor-upstream-frontend"
                cidr_block      = "172.16.128.0/24"
                pod_cidr        = "10.64.0.0/16"
                service_cidr    = "10.128.0.0/16"
                nat_gateway     = "172.16.4.1"
                nat_cidr_block  = "172.16.4.0/24"
                nat_cidr_index  = 4
                interface_alias = "v_harbor"
                runtime         = "talos"
                mac_address     = "52:54:00:00:10:00"
                node_ips        = ["172.16.128.200"]
                vip             = "172.16.128.250"
                tags            = []
                ip_range        = { start_ip = 200, end_ip = 205 }
                nat_dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
          infrastructure = {
            example-harbor-upstream-frontend = {
              runtime         = "talos"
              backend_servers = [{ ip = "172.16.128.200", name = "node-00" }]
              network = {
                hostonly = {
                  bridge_name = "virbr128"
                  cidr        = "172.16.128.0/24"
                  gateway     = "172.16.128.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend"
                  prefix      = 24
                }
                nat = {
                  bridge_name = "virbr4"
                  cidr        = "172.16.4.0/24"
                  gateway     = "172.16.4.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend-nat"
                  prefix      = 24
                  stage       = "example"
                  dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                }
              }
              service_vip_config = {
                vip  = "172.16.128.250"
                tags = []
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
        }
        foundation_network_global = {
          domain_suffix    = "example.internal"
          network_baseline = { global_mtu = 1450, global_mss = 1360, node_exporter_port = 9100 }
        }
        foundation_pki = {
          map = {
            harbor-upstream-frontend = {
              key         = "harbor-upstream-frontend"
              ttl_stage   = "example"
              has_ingress = false
              dns_san     = ["harbor-upstream.example.internal"]
              ou          = ["platform"]
              auth_config = { method = "jwt", path = "example-auth" }
            }
          }
        }
        foundation_storage = {
          infrastructure = {
            "example-harbor-upstream-frontend-node--200-data" = {
              pool_name      = "example-pool"
              volume_name    = "example-harbor-upstream-frontend-node--200-data.raw"
              os_disk_format = "raw"
            }
          }
        }
        foundation_vault_path = {
          owner_code = "example-owner"
          kv_paths = {
            harbor-upstream = {
              frontend = {
                app            = "example-owner/harbor-upstream/frontend/app"
                cluster_config = "example-owner/harbor-upstream/frontend/cluster-config"
              }
            }
            spire = {
              child = {
                join_token = "example-owner/spire/child/join-token"
              }
            }
          }
        }
        foundation_bastion_network = {
          network_name = "vault-bastion-publish"
          addresses = {
            example-harbor-upstream-frontend = ["172.16.0.11/24"]
          }
        }
        foundation_ssh = {
          usernames          = { example-harbor-upstream-frontend = "harboradmin" }
          config_paths       = { example-harbor-upstream-frontend = "variables.tf" }
          identity_key_paths = { example-harbor-upstream-frontend = "variables.tf" }
          public_key_paths   = { example-harbor-upstream-frontend = "variables.tf" }
        }
        foundation_paths = {
          ansible_root  = "/tmp/ansible"
          scripts_root  = "/tmp/scripts"
          packer_output = "./tests/fixtures/packer"
        }
      }
    }
  }

  assert {
    condition     = output.runtime.name == "talos" && output.runtime.kubernetes_native == true
    error_message = "Talos runtime must expose runtime = { name = \"talos\", kubernetes_native = true }."
  }

  assert {
    condition     = output.talos_cluster.enabled == true && output.generic_cluster.enabled == false
    error_message = "Talos runtime must enable talos_cluster and disable generic_cluster."
  }

  assert {
    condition     = local.downstream_pki_listener_bundle == null
    error_message = "Talos runtime must not store listener private keys in Terraform state."
  }

  assert {
    condition     = length(module.establish_platform_harbor_upstream_talos_cluster) == 1 && length(module.helm_chart_cilium) == 1 && length(module.credential_harbor_upstream_talos) == 1 && length(module.establish_platform_harbor_upstream_generic_cluster) == 0 && !contains(keys(local.ansible_template_vars), "platform_rke2_bootstrap_helm_charts")
    error_message = "Talos runtime must enable only Talos cluster, Cilium, and credential modules; platform-harbor-upstream-operators owns cert-manager and external-secrets."
  }

  assert {
    condition     = local.harbor_upstream_chart_repository.cilium == "oci://quay.io/cilium/charts"
    error_message = "Talos Harbor Upstream must pull Cilium from upstream OCI registry before Harbor serves as a mirror."
  }

  assert {
    condition     = output.talos_cluster.kubeconfig_kv == "example-owner/harbor-upstream/frontend/cluster-config" && local.talos_volume.name == "harbor-data"
    error_message = "Talos Harbor Upstream must publish cluster_config KV path matching platform-harbor-upstream-addons and default harbor-data volume."
  }

  assert {
    condition     = contains(keys(local.talos_nodes["00"].extra_networks), "vault-bastion-publish")
    error_message = "Talos Harbor Upstream nodes must receive Bastion publish addresses from foundation_bastion_network."
  }
}

run "talos_runtime_rejects_missing_talos_inputs" {
  command = plan

  expect_failures = [terraform_data.talos_inputs_validation]

  override_data {
    target = data.terraform_remote_state.foundation_libvirt_resources
    values = {
      outputs = {
        foundation_topology = {
          identity = {
            harbor-upstream = {
              frontend = {
                cluster_name      = "example-harbor-upstream-frontend"
                stage             = "example"
                storage_pool_name = "example-pool"
                bridge_name_host  = "virbr128"
                bridge_name_nat   = "virbr4"
                node_name_prefix  = "example-harbor-upstream-frontend-node-"
                ansible_inventory = "inv-example"
                ssh_config        = "ssh-example"
                groups = {
                  talos = { node_name_prefix = "example-harbor-upstream-frontend-node-" }
                }
              }
            }
          }
          network = {
            harbor-upstream = {
              frontend = {
                segment_key     = "harbor-upstream-frontend"
                cidr_block      = "172.16.128.0/24"
                pod_cidr        = "10.64.0.0/16"
                service_cidr    = "10.128.0.0/16"
                nat_gateway     = "172.16.4.1"
                nat_cidr_block  = "172.16.4.0/24"
                nat_cidr_index  = 4
                interface_alias = "v_harbor"
                runtime         = "talos"
                mac_address     = "52:54:00:00:10:00"
                node_ips        = ["172.16.128.200"]
                vip             = "172.16.128.250"
                tags            = []
                ip_range        = { start_ip = 200, end_ip = 205 }
                nat_dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
          infrastructure = {
            example-harbor-upstream-frontend = {
              runtime         = "talos"
              backend_servers = [{ ip = "172.16.128.200", name = "node-00" }]
              network = {
                hostonly = {
                  bridge_name = "virbr128"
                  cidr        = "172.16.128.0/24"
                  gateway     = "172.16.128.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend"
                  prefix      = 24
                }
                nat = {
                  bridge_name = "virbr4"
                  cidr        = "172.16.4.0/24"
                  gateway     = "172.16.4.1"
                  mtu         = 1450
                  name        = "example-harbor-upstream-frontend-nat"
                  prefix      = 24
                  stage       = "example"
                  dhcp        = { start = "172.16.4.10", end = "172.16.4.20" }
                }
              }
              service_vip_config = {
                vip  = "172.16.128.250"
                tags = []
                ports = {
                  https = {
                    frontend_port            = 443
                    backend_port             = 443
                    health_check_type        = "http"
                    health_check_http_path   = "/api/v2.0/health"
                    health_check_http_expect = "200"
                    health_check_ssl         = true
                    send_proxy_v2            = false
                  }
                  metrics = {
                    frontend_port            = 9090
                    backend_port             = 9090
                    health_check_type        = "tcp"
                    health_check_http_path   = ""
                    health_check_http_expect = ""
                    health_check_ssl         = false
                    send_proxy_v2            = false
                  }
                }
              }
            }
          }
        }
        foundation_network_global = {
          domain_suffix    = "example.internal"
          network_baseline = { global_mtu = 1450, global_mss = 1360, node_exporter_port = 9100 }
        }
        foundation_pki = {
          map = {
            harbor-upstream-frontend = {
              key         = "harbor-upstream-frontend"
              ttl_stage   = "example"
              has_ingress = false
              dns_san     = ["harbor-upstream.example.internal"]
              ou          = ["platform"]
              auth_config = { method = "jwt", path = "example-auth" }
            }
          }
        }
        foundation_storage = {
          infrastructure = {}
        }
        foundation_vault_path = {
          owner_code = "example-owner"
          kv_paths = {
            harbor-upstream = {
              frontend = {
                app            = "example-owner/harbor-upstream/frontend/app"
                cluster_config = "example-owner/harbor-upstream/frontend/cluster-config"
              }
            }
            spire = {
              child = {
                join_token = "example-owner/spire/child/join-token"
              }
            }
          }
        }
        foundation_bastion_network = {
          network_name = "vault-bastion-publish"
          addresses = {
            example-harbor-upstream-frontend = ["172.16.0.11/24"]
          }
        }
        foundation_ssh = {
          usernames          = { example-harbor-upstream-frontend = "harboradmin" }
          config_paths       = { example-harbor-upstream-frontend = "variables.tf" }
          identity_key_paths = { example-harbor-upstream-frontend = "variables.tf" }
          public_key_paths   = { example-harbor-upstream-frontend = "variables.tf" }
        }
        foundation_paths = {
          ansible_root  = "/tmp/ansible"
          scripts_root  = "/tmp/scripts"
          packer_output = "/tmp/packer"
        }
      }
    }
  }
}
