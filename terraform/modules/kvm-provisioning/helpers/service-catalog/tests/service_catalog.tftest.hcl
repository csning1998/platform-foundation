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

run "derives_kubernetes_pod_service_and_egress_cidrs" {
  command = plan

  variables {
    network_baseline = {
      cidr_block           = "172.16.0.0/16"
      pod_network_cidr     = "10.0.0.0/9"
      service_network_cidr = "10.128.0.0/12"
      host_vip_offset      = 250
      global_mac_prefix    = "52:54:00"
      global_mtu           = 1450
      global_mss           = 1360
      node_exporter_port   = 9100
      cidr_subnet_bits     = 8
    }

    service_catalog = {
      "svc-k8s" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "control" = {
            provider       = "kvm"
            runtime        = "talos"
            cidr_index     = 248
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 202 }
          }
        }
      }
      "svc-vm" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "app" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 131
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  assert {
    condition     = output.topology_network["svc-k8s"]["control"].pod_cidr == "10.124.0.0/17"
    error_message = "Kubernetes component pod_cidr must derive from pod_network_cidr and cidr_index."
  }

  assert {
    condition     = output.topology_network["svc-k8s"]["control"].service_cidr == "10.143.128.0/20"
    error_message = "Kubernetes component service_cidr must derive from service_network_cidr and cidr_index."
  }

  assert {
    condition     = output.topology_network["svc-k8s"]["control"].egress_cidr == "172.16.248.0/24"
    error_message = "Kubernetes component egress_cidr must equal its node cidr_block."
  }

  assert {
    condition     = output.topology_network["svc-vm"]["app"].pod_cidr == null
    error_message = "Non-Kubernetes component pod_cidr must be null."
  }

  assert {
    condition     = output.topology_network["svc-vm"]["app"].service_cidr == null
    error_message = "Non-Kubernetes component service_cidr must be null."
  }

  assert {
    condition     = output.topology_network["svc-vm"]["app"].egress_cidr == "172.16.131.0/24"
    error_message = "Non-Kubernetes component egress_cidr must equal its node cidr_block."
  }
}

run "rejects_overlapping_pod_and_service_network_cidrs" {
  command = plan

  variables {
    network_baseline = {
      cidr_block           = "172.16.0.0/16"
      pod_network_cidr     = "10.0.0.0/8"
      service_network_cidr = "10.128.0.0/12"
      host_vip_offset      = 250
      global_mac_prefix    = "52:54:00"
      global_mtu           = 1450
      global_mss           = 1360
      node_exporter_port   = 9100
      cidr_subnet_bits     = 8
    }

    service_catalog = {
      "svc-k8s" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "control" = {
            provider       = "kvm"
            runtime        = "talos"
            cidr_index     = 129
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  expect_failures = [
    var.network_baseline,
  ]
}

run "rejects_overlapping_host_and_pod_network_cidrs" {
  command = plan

  variables {
    network_baseline = {
      cidr_block           = "172.16.0.0/16"
      pod_network_cidr     = "172.16.0.0/12"
      service_network_cidr = "10.128.0.0/12"
      host_vip_offset      = 250
      global_mac_prefix    = "52:54:00"
      global_mtu           = 1450
      global_mss           = 1360
      node_exporter_port   = 9100
      cidr_subnet_bits     = 8
    }

    service_catalog = {
      "svc-k8s" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "control" = {
            provider       = "kvm"
            runtime        = "talos"
            cidr_index     = 129
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  expect_failures = [
    var.network_baseline,
  ]
}

run "rejects_pod_network_cidr_exceeding_32_bits_with_subnet_bits" {
  command = plan

  variables {
    network_baseline = {
      cidr_block           = "172.16.0.0/16"
      pod_network_cidr     = "10.0.0.0/25"
      service_network_cidr = "10.128.0.0/12"
      host_vip_offset      = 250
      global_mac_prefix    = "52:54:00"
      global_mtu           = 1450
      global_mss           = 1360
      node_exporter_port   = 9100
      cidr_subnet_bits     = 8
    }

    service_catalog = {
      "svc-k8s" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "control" = {
            provider       = "kvm"
            runtime        = "talos"
            cidr_index     = 129
            os_disk_format = "raw"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  expect_failures = [
    var.network_baseline,
  ]
}

run "rejects_duplicate_subdomain_across_components_of_same_service" {
  command = plan

  variables {
    service_catalog = {
      "svc-shared" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 139
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "a" = { subdomains = ["api"], target = "vip" }
            }
          }
          "backend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 140
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "b" = { subdomains = ["api"], target = "vip" }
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

run "rejects_non_frontend_subdomain_colliding_with_frontend_default_hostname" {
  command = plan

  variables {
    service_catalog = {
      "svc-default-clash" = {
        owner        = "example-team"
        project_code = "example-owner"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 141
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
          "backend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 142
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
            ingress = {
              "b" = { subdomains = ["svc-default-clash"], target = "vip" }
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

run "deduplicates_trailing_service_segment_in_cluster_name" {
  command = plan

  variables {
    service_catalog = {
      "observability" = {
        owner        = "sre"
        project_code = "example-observability"
        stage        = "production"
        components = {
          "minio" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 156
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
      "distinct" = {
        owner        = "sre"
        project_code = "example-observability"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 157
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  assert {
    condition     = output.topology_identity["observability"]["minio"].cluster_name == "example-observability-minio"
    error_message = "cluster_name must drop the duplicated trailing service segment."
  }

  assert {
    condition     = output.topology_identity["observability"]["minio"].storage_pool_name == "example-observability-minio-pool"
    error_message = "storage_pool_name must derive from the deduplicated cluster_name."
  }

  assert {
    condition     = output.topology_identity["distinct"]["frontend"].cluster_name == "example-observability-distinct-frontend"
    error_message = "cluster_name must retain non-duplicated service segments."
  }
}

run "rejects_colliding_deduplicated_cluster_name" {
  command = plan

  variables {
    service_catalog = {
      "observability" = {
        owner        = "sre"
        project_code = "example-observability"
        stage        = "production"
        components = {
          "distinct-frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 156
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
      "distinct" = {
        owner        = "sre"
        project_code = "example-observability"
        stage        = "production"
        components = {
          "frontend" = {
            provider       = "kvm"
            runtime        = "baremetal"
            cidr_index     = 157
            os_disk_format = "qcow2"
            ip_range       = { start_ip = 200, end_ip = 200 }
          }
        }
      }
    }
  }

  expect_failures = [
    var.service_catalog,
  ]
}
