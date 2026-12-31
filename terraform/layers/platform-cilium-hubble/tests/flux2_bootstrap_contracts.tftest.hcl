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
  target = module.establish_platform_cilium_hubble_talos_cluster
  outputs = {
    topology = {
      hostonly_addresses = { "00" = "172.16.129.10" }
      bootstrap_node_key = "00"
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
  target = module.credential_cilium_hubble
}

override_data {
  target = module.helm_chart_cilium.data.http.gateway_api_crds[0]
  values = {
    response_body = ""
  }
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          cilium = {
            hubble = {
              cluster_name      = "example-cilium-hubble"
              node_name_prefix  = "example-cilium-hubble-node"
              storage_pool_name = "example-pool"
            }
          }
        }
        network = {
          cilium = {
            hubble = {
              network_name = "example-net-129"
              bridge_name  = "br129"
              cidr_block   = "172.16.129.0/24"
              gateway      = "172.16.129.1"
              vip          = "172.16.129.250"
              pod_cidr     = "10.244.129.0/24"
              service_cidr = "10.96.129.0/24"
              cidr_index   = 129
              nat_network  = "example-nat-129"
              nat_bridge   = "brnat129"
              nat_cidr     = "172.16.5.0/24"
            }
          }
        }
        infrastructure = {
          example-cilium-hubble = {
            network = {
              hostonly = {
                name    = "example-net-129"
                bridge  = "br129"
                cidr    = "172.16.129.0/24"
                gateway = "172.16.129.1"
                mtu     = 1500
              }
              nat = {
                name   = "example-nat-129"
                bridge = "brnat129"
                cidr   = "172.16.5.0/24"
                mtu    = 1500
              }
            }
            service_vip_config = { vip = "172.16.129.250", tags = [], ports = {} }
          }
        }
        segments = {}
      }
      foundation_network_global = {
        network_baseline = {
          global_mtu      = 1500
          host_vip_offset = 250
        }
      }
      foundation_pki = {
        map = {
          cilium-hubble = {
            dns_san = ["cilium-hubble.example.internal"]
            ou      = ["platform"]
          }
        }
      }
      vault_downstream_tenants = {
        registry_mount = "registry"
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          cilium = {
            hubble = { cluster_config = "example-owner/cilium/hubble/cluster" }
          }
        }
        addon_paths = {
          hubble_ui = "example-owner/addons/hubble-ui"
        }
      }
      foundation_paths = {
        packer_output = "/tmp/example-packer-output"
      }
      foundation_bastion_network = {
        network_name = "example-bastion-net"
        addresses = {
          example-cilium-hubble = ["172.16.254.10/24"]
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://172.16.127.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        cilium = {
          hubble = {
            auth_mount                 = "example-auth"
            role_name                  = "example-role"
            cluster_issuer_policy      = "example-issuer-policy"
            mesh_cluster_issuer_policy = "example-mesh-issuer-policy"
            external_secrets_policy    = "example-es-policy"
          }
        }
      }
      vault_downstream_tenants = {
        registry_mount = "registry"
      }
      foundation_vault_path = {
        kv_paths = {
          harbor-upstream = {
            frontend = { robot = "example-owner/harbor-upstream/frontend/robot" }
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
      vault_downstream_pki_configuration = { path = "pki-intermediate" }
      vault_bastion_pki_trust_anchors    = { content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUIKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo=" }
      mesh_pki = {
        mount_path  = "pki-mesh"
        ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
        role_names  = { example-cilium-hubble = "example-cilium-hubble-mesh" }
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
            "cilium/hubble" = "oci://harbor.example.internal/flux-example-owner/cilium/hubble"
          }
        }
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  node_config = {
    "00" = { ip_suffix = 10, vcpu = 2, ram = 3072 }
  }
  talos_config = {
    target_component   = { service = "cilium", component = "hubble" }
    talos_version      = "v1.15.0"
    kubernetes_version = "v1.36.5"
    installer_registry = "factory.talos.dev"
    gateway_api = {
      version = "v1.6.1"
      sha256  = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    }
  }
  helm_chart_version = {
    cilium = "1.20.2"
  }
}

run "renders_only_cilium_inline_manifest_in_layer_1" {
  command = plan

  assert {
    condition     = contains(keys(module.helm_chart_cilium.inline_manifests), "cilium")
    error_message = "platform-cilium-hubble must embed only Cilium inline; operators and Flux2 reside in platform-cilium-hubble-operators."
  }
}
