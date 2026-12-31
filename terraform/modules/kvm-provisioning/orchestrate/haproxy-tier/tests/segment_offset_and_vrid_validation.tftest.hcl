variables {
  runtime_config = {
    runtime                    = "ubuntu"
    kubernetes_native_runtimes = ["talos", "rke2", "kubeadm", "microk8s"]
  }

  node_config = {
    node_keys = ["00", "01"]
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

run "rejects_extra_ip_offset_colliding_with_gateway_as_blocking_validation" {
  command = plan

  variables {
    segment_config = {
      excluded_cluster_name = "example-owner-haproxy-frontend"
      extra_ip_offset       = 1
      infrastructure_map = {
        "example-owner-svc-a" = {
          runtime = "rhel"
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
      }
    }
  }

  expect_failures = [var.segment_config]
}

run "rejects_extra_ip_offset_overflowing_subnet_broadcast_as_blocking_validation" {
  command = plan

  variables {
    segment_config = {
      excluded_cluster_name = "example-owner-haproxy-frontend"
      extra_ip_offset       = 254
      infrastructure_map = {
        "example-owner-svc-a" = {
          runtime = "rhel"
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
      }
    }
  }

  expect_failures = [var.segment_config]
}

run "blocks_duplicate_vrid_via_variable_validation" {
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

  expect_failures = [var.segment_config]
}
