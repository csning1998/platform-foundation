variables {
  domain_suffix = "example.invalid"

  network_baseline = {
    cidr_block         = "172.16.0.0/16"
    host_vip_offset    = 250
    global_mac_prefix  = "52:54:00"
    global_mtu         = 1450
    global_mss         = 1360
    node_exporter_port = 9100
  }
}

run "derives_dns_targets_and_omits_role_name" {
  command = plan

  variables {
    service_catalog = {
      "svc-k8s" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "hubble" = {
            provider       = "kvm"
            runtime        = "talos"
            cidr_index     = 129
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 202 }
            ingress = {
              "ui" = {
                subdomains = ["hubble"]
                target     = "vip_offset"
                ip_offset  = 1
              }
            }
          }
        }
      }
      "svc-proxy" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 131
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "stats" = {
                subdomains = ["stats"]
                target     = "node"
                node_index = 0
              }
            }
          }
        }
      }
      "svc-rke2" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "worker" = {
            provider       = "kvm"
            runtime        = "rke2"
            cidr_index     = 132
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 201 }
            ingress = {
              "app" = {
                subdomains = ["app"]
              }
            }
          }
        }
      }
    }
  }

  assert {
    condition     = !contains(keys(output.pki_map["svc-proxy-frontend"]), "role_name")
    error_message = "pki_map entries must omit the unread role_name field."
  }

  assert {
    condition     = output.pki_map["svc-k8s-hubble"].auth_config.method == "jwt"
    error_message = "Talos components must retain jwt in auth_config.method."
  }

  assert {
    condition     = output.pki_map["svc-rke2-worker"].auth_config.method == "kubernetes"
    error_message = "RKE2 components must use kubernetes auth_config.method."
  }

  assert {
    condition     = contains(output.kubernetes_runtimes, "rke2") && contains(output.kubernetes_runtimes, "talos")
    error_message = "kubernetes_runtimes must include rke2 and talos."
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "hubble.svc-k8s.production.example.invalid"
      ip       = "172.16.129.251"
    })
    error_message = "vip_offset ingress must resolve to host_vip_offset + ip_offset."
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "stats.svc-proxy.production.example.invalid"
      ip       = "172.16.131.200"
    })
    error_message = "node ingress must resolve to node_ips[node_index]."
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "app.svc-rke2.production.example.invalid"
      ip       = "172.16.132.250"
    })
    error_message = "default ingress target must resolve to the segment VIP."
  }

  assert {
    condition     = contains(output.pki_map["svc-k8s-hubble"].dns_san, "hubble.svc-k8s.production.example.invalid")
    error_message = "pki_map dns_san must include vip_offset ingress hostnames."
  }

  assert {
    condition     = contains(output.pki_map["svc-proxy-frontend"].dns_san, "stats.svc-proxy.production.example.invalid")
    error_message = "pki_map dns_san must include node ingress hostnames."
  }
}

run "rejects_invalid_ingress_target" {
  command = plan

  variables {
    service_catalog = {
      "svc-invalid" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 133
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "bad" = {
                subdomains = ["bad"]
                target     = "unknown"
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}

run "rejects_vip_offset_without_ip_offset" {
  command = plan

  variables {
    service_catalog = {
      "svc-invalid" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 134
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "bad" = {
                subdomains = ["bad"]
                target     = "vip_offset"
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}

run "rejects_out_of_bounds_node_index" {
  command = plan

  variables {
    service_catalog = {
      "svc-invalid" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 135
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "bad" = {
                subdomains = ["bad"]
                target     = "node"
                node_index = 5
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}

run "resolves_ha_node_index_numerically_across_digit_boundary" {
  command = plan

  variables {
    service_catalog = {
      "svc-ha" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "cluster" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 136
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 9, end_ip = 11 }
            data_disks     = null
            ingress = {
              "node0" = { subdomains = ["n0"], target = "node", node_index = 0 }
              "node1" = { subdomains = ["n1"], target = "node", node_index = 1 }
              "node2" = { subdomains = ["n2"], target = "node", node_index = 2 }
            }
          }
        }
      }
    }
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "n0.svc-ha.production.example.invalid"
      ip       = "172.16.136.9"
    })
    error_message = "node_index 0 must resolve numerically to .9."
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "n1.svc-ha.production.example.invalid"
      ip       = "172.16.136.10"
    })
    error_message = "node_index 1 must resolve numerically to .10 rather than lexicographically sorting .10 before .9."
  }

  assert {
    condition = contains(output.dns_records, {
      hostname = "n2.svc-ha.production.example.invalid"
      ip       = "172.16.136.11"
    })
    error_message = "node_index 2 must resolve numerically to .11."
  }
}

run "rejects_vip_offset_colliding_with_node_ip_range" {
  command = plan

  variables {
    service_catalog = {
      "svc-collision" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 137
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 202 }
            ingress = {
              "bad" = {
                subdomains = ["bad"]
                target     = "vip_offset"
                ip_offset  = -50
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}

run "rejects_duplicate_hostname_mapped_to_conflicting_ips" {
  command = plan

  variables {
    service_catalog = {
      "svc-dns-race" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 138
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 202 }
            ingress = {
              "vip_stats"  = { subdomains = ["stats"], target = "vip" }
              "node_stats" = { subdomains = ["stats"], target = "node", node_index = 0 }
            }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}
