variables {
  runtime_config = {
    runtime                    = "ubuntu"
    kubernetes_native_runtimes = ["talos", "rke2", "kubeadm", "microk8s"]
  }

  segment_config = {
    excluded_cluster_name = "example-owner-haproxy-frontend"
    extra_ip_offset       = 240
    infrastructure_map = {
      "example-owner-haproxy-frontend" = {
        runtime = "ubuntu"
        network = {
          hostonly = {
            name    = "example-haproxy-ho"
            cidr    = "192.0.10.0/24"
            prefix  = 24
            gateway = "192.0.10.1"
          }
        }
        service_vip_config = {
          vip = "192.0.10.250"
          ports = {
            stats = {
              frontend_port = 8404
            }
          }
        }
        backend_servers = [
          {
            name = "haproxy-00"
            ip   = "192.0.10.10"
          }
        ]
      }
      "example-owner-gitaly-frontend" = {
        runtime = "rhel"
        network = {
          hostonly = {
            name    = "example-gitaly-ho"
            cidr    = "192.0.20.0/24"
            prefix  = 24
            gateway = "192.0.20.1"
          }
        }
        service_vip_config = {
          vip = "192.0.20.250"
          ports = {
            grpc = {
              frontend_port     = 8075
              backend_port      = 8075
              protocol          = "tcp"
              health_check_type = "tcp"
            }
          }
        }
        backend_servers = [
          {
            name = "gitaly-00"
            ip   = "192.0.20.10"
          }
        ]
      }
      "example-owner-talos-cluster" = {
        runtime = "talos"
        network = {
          hostonly = {
            name    = "example-talos-ho"
            cidr    = "192.0.30.0/24"
            prefix  = 24
            gateway = "192.0.30.1"
          }
        }
        service_vip_config = {
          vip = "192.0.30.250"
          ports = {
            api = {
              frontend_port = 6443
            }
          }
        }
        backend_servers = [
          {
            name = "talos-00"
            ip   = "192.0.30.10"
          }
        ]
      }
    }
  }

  node_config = {
    node_keys = ["01", "00"]
  }

  haproxy_config = {
    cluster_name         = "example-owner-haproxy-frontend"
    owner_code           = "example-owner"
    credential_kv_path   = "example-owner/haproxy/frontend"
    listen_ip            = "192.0.10.10"
    stats_port           = 8404
    ca_bundle_b64        = "Q0E="
    pki_mount            = "pki-leaf-example"
    pki_role             = "example-owner-haproxy-frontend"
    common_name          = "haproxy.example.internal"
    alt_names            = "haproxy.example.internal"
    ip_sans              = "192.0.10.10"
    metrics_source_cidrs = ["192.0.155.0/24"]
    global_mss           = 1360
    access_scope         = "192.0.10.0/24"
  }
}

run "fronts_only_non_kubernetes_segments_and_computes_deterministic_extra_networks" {
  command = plan

  assert {
    condition     = output.runtime.name == "ubuntu" && output.runtime.kubernetes_native == false
    error_message = "runtime output must classify ubuntu as non-Kubernetes-native."
  }

  assert {
    condition     = tolist(output.topology.fronted_segments) == tolist(["example-owner-gitaly-frontend"])
    error_message = "Only non-Kubernetes segments excluding the HAProxy cluster itself must be fronted."
  }

  assert {
    condition     = output.topology.extra_networks_by_node["00"]["example-gitaly-ho"] == "192.0.20.240/24"
    error_message = "Sorted first node key 00 must receive extra_ip_offset 240."
  }

  assert {
    condition     = output.topology.extra_networks_by_node["01"]["example-gitaly-ho"] == "192.0.20.241/24"
    error_message = "Sorted second node key 01 must receive extra_ip_offset 241."
  }

  assert {
    condition     = length(output.topology.service_segments) == 1 && output.topology.service_segments[0].vrid == 20 && length(output.topology.service_segments[0].interface_alias) == 15
    error_message = "service_segments must derive VRID from third octet and a 15-byte interface alias."
  }

  assert {
    condition     = output.ansible_config.extra_vars.platform_haproxy_listen_ip == "192.0.10.10"
    error_message = "ansible_config.extra_vars must emit prefixed platform_haproxy_* keys."
  }

  assert {
    condition     = output.ansible_config.extra_vars.platform_haproxy_stats_port == 8404
    error_message = "ansible_config.extra_vars must emit platform_haproxy_stats_port."
  }

  assert {
    condition     = output.ansible_config.extra_vars.platform_haproxy_owner_code == "example-owner"
    error_message = "ansible_config.extra_vars must emit platform_haproxy_owner_code."
  }

  assert {
    condition     = output.topology.service_segments[0].ports["grpc"].health_check_type == "tcp"
    error_message = "service_segments must preserve port health_check_type for the HAProxy template."
  }
}

run "rejects_duplicate_vrid_segments" {
  command = plan

  variables {
    segment_config = {
      excluded_cluster_name = "example-owner-haproxy-frontend"
      extra_ip_offset       = 240
      infrastructure_map = {
        "example-owner-svc-a" = {
          runtime = "fedora"
          network = {
            hostonly = {
              name    = "example-a-ho"
              cidr    = "192.0.20.0/24"
              prefix  = 24
              gateway = "192.0.20.1"
            }
          }
          service_vip_config = {
            vip   = "192.0.20.250"
            ports = {}
          }
          backend_servers = [{ name = "a-00", ip = "192.0.20.10" }]
        }
        "example-owner-svc-b" = {
          runtime = "rhel"
          network = {
            hostonly = {
              name    = "example-b-ho"
              cidr    = "198.51.20.0/24"
              prefix  = 24
              gateway = "198.51.20.1"
            }
          }
          service_vip_config = {
            vip   = "198.51.20.250"
            ports = {}
          }
          backend_servers = [{ name = "b-00", ip = "198.51.20.10" }]
        }
      }
    }
  }

  expect_failures = [
    check.haproxy_vrid_valid,
  ]
}
