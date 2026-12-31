variables {
  global_topology_identity = {
    "svc-app" = {
      "frontend" = {
        cluster_name      = "example-owner-svc-app-frontend"
        stage             = "production"
        storage_pool_name = "example-owner-svc-app-frontend-pool"
        bridge_name_host  = "vbr01234567"
        bridge_name_nat   = "vbr01234567-n"
        node_name_prefix  = "example-owner-svc-app-frontend-node"
        ansible_inventory = "inventory-example-owner-svc-app-frontend.yaml"
        ssh_config        = "ssh_example-owner-svc-app-frontend"
        groups            = {}
      }
    }
  }

  global_topology_network = {
    "svc-app" = {
      "frontend" = {
        segment_key     = "svc-app-frontend"
        cidr_block      = "172.16.130.0/24"
        nat_gateway     = "172.16.6.1"
        nat_cidr_block  = "172.16.6.0/24"
        nat_cidr_index  = 6
        interface_alias = "v_svcappfr_0123"
        runtime         = "baremetal"
        mac_address     = "52:54:00:01:02:03"
        node_ips        = ["172.16.130.200"]
        vip             = "172.16.130.250"
        tags            = []
        ip_range        = { start_ip = 200, end_ip = 200 }
        nat_dhcp        = { start = "172.16.6.100", end = "172.16.6.199" }
        ports           = {}
      }
    }
  }

  global_pki_map = {
    "svc-app-frontend" = {
      key         = "svc-app-frontend"
      ttl_stage   = "production"
      has_ingress = true
      dns_san     = ["app.production.example.invalid"]
      ou          = ["Provider=kvm", "Env=production", "Owner=example-team", "Project=example-owner", "Runtime=baremetal", "Tag="]
      auth_config = { method = "jwt", path = "jwt" }
      oidc_client = null
    }
  }

  global_network_baseline = {
    global_mss         = 1360
    global_mtu         = 1450
    node_exporter_port = 9100
  }

  infrastructure_map = {
    "example-owner-svc-app-frontend" = {
      network = {
        hostonly = {
          bridge_name = "vbr01234567"
          cidr        = "172.16.130.0/24"
          gateway     = "172.16.130.1"
          mtu         = 1450
          name        = "example-owner-svc-app-frontend"
          prefix      = 24
        }
        nat = {
          bridge_name = "vbr01234567-n"
          cidr        = "172.16.6.0/24"
          gateway     = "172.16.6.1"
          mtu         = 1450
          name        = "example-owner-svc-app-frontend-nat"
          prefix      = 24
          stage       = "production"
          dhcp        = { start = "172.16.6.100", end = "172.16.6.199" }
        }
      }
      service_vip_config = { vip = "172.16.130.250", tags = [], ports = {} }
      backend_servers    = [{ ip = "172.16.130.200", name = "example-owner-svc-app-frontend-node-200" }]
      runtime            = "baremetal"
    }
  }

  target_config = {
    clusters = {
      primary = "example-owner-svc-app-frontend"
    }
  }

  image_config = {
    distro          = "ubuntu"
    version         = "26.04"
    service         = "baremetal-app"
    service_version = "1.0.0"
  }

  service_config = {
    primary = {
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

  host_config = {
    packer_output_root = "../../../packer/output"
    guest_usernames = {
      "example-owner-svc-app-frontend" = "operator"
    }
  }
}

run "exposes_n2_renamed_inputs_and_outputs" {
  command = plan

  variables {
    vault_downstream_config = {
      service_vip = "172.16.127.250"
      pki_outputs = {
        vault_downstream_pki_configuration = {
          path = "pki-owner-example-owner"
          leaf_roles = {
            "svc-app-frontend" = {
              id              = "id-1"
              name            = "example-owner-svc-app-frontend"
              allowed_domains = ["app.production.example.invalid"]
            }
          }
        }
        vault_bastion_pki_trust_anchors = {
          path        = "/etc/ssl/example-anchors.pem"
          content_b64 = "Y2E="
        }
        vault_downstream_pki_issuer_cert_b64 = "aXNzdWVy"
      }
    }
  }

  assert {
    condition     = output.vault_downstream.service_vip == "172.16.127.250"
    error_message = "vault_downstream.service_vip output must mirror the input VIP."
  }

  assert {
    condition     = output.vault_downstream.url == "https://172.16.127.250:443"
    error_message = "vault_downstream.url output must derive the HTTPS URL from vault_downstream_config.service_vip."
  }

  assert {
    condition     = output.compute.guest_vm_credentials.username == "operator"
    error_message = "compute.guest_vm_credentials output must expose the guest username."
  }

  assert {
    condition     = output.vault_agent.identity_base.vault_endpoint == "https://172.16.127.250:443"
    error_message = "vault_agent.identity_base.vault_endpoint must use vault_downstream.url."
  }

  assert {
    condition     = output.vault_agent.identity_base.role_name == "example-owner-svc-app-frontend"
    error_message = "vault_agent.identity_base.role_name must resolve from vault_downstream_pki_configuration."
  }

  assert {
    condition     = output.vault_agent.identity_base.ca_cert_b64 == "Y2E="
    error_message = "vault_agent.identity_base.ca_cert_b64 must resolve from vault_bastion_pki_trust_anchors."
  }

  assert {
    condition     = output.vault_agent.identity_base.issuer_ca_b64 == "aXNzdWVy"
    error_message = "vault_agent.identity_base.issuer_ca_b64 must resolve from vault_downstream_pki_issuer_cert_b64."
  }

  assert {
    condition     = output.vault_agent.identity_base.pki_mount_path == "pki-owner-example-owner"
    error_message = "vault_agent.identity_base.pki_mount_path must resolve from vault_downstream_pki_configuration."
  }
}

run "isolates_multi_role_ha_vault_identities_and_images" {
  command = plan

  variables {
    global_topology_identity = {
      "svc-app" = {
        "frontend" = {
          cluster_name      = "example-owner-svc-app-frontend"
          stage             = "production"
          storage_pool_name = "example-owner-svc-app-frontend-pool"
          bridge_name_host  = "vbr01234567"
          bridge_name_nat   = "vbr01234567-n"
          node_name_prefix  = "example-owner-svc-app-frontend-node"
          ansible_inventory = "inventory-example-owner-svc-app-frontend.yaml"
          ssh_config        = "ssh_example-owner-svc-app-frontend"
          groups            = {}
        }
        "replica" = {
          cluster_name      = "example-owner-svc-app-replica"
          stage             = "production"
          storage_pool_name = "example-owner-svc-app-replica-pool"
          bridge_name_host  = "vbr89abcdef"
          bridge_name_nat   = "vbr89abcdef-n"
          node_name_prefix  = "example-owner-svc-app-replica-node"
          ansible_inventory = "inventory-example-owner-svc-app-replica.yaml"
          ssh_config        = "ssh_example-owner-svc-app-replica"
          groups            = {}
        }
      }
    }

    global_topology_network = {
      "svc-app" = {
        "frontend" = {
          segment_key     = "svc-app-frontend"
          cidr_block      = "172.16.130.0/24"
          nat_gateway     = "172.16.6.1"
          nat_cidr_block  = "172.16.6.0/24"
          nat_cidr_index  = 6
          interface_alias = "v_svcappfr_0123"
          runtime         = "baremetal"
          mac_address     = "52:54:00:01:02:03"
          node_ips        = ["172.16.130.200", "172.16.130.201", "172.16.130.202"]
          vip             = "172.16.130.250"
          tags            = []
          ip_range        = { start_ip = 200, end_ip = 202 }
          nat_dhcp        = { start = "172.16.6.100", end = "172.16.6.199" }
          ports           = {}
        }
        "replica" = {
          segment_key     = "svc-app-replica"
          cidr_block      = "172.16.131.0/24"
          nat_gateway     = "172.16.7.1"
          nat_cidr_block  = "172.16.7.0/24"
          nat_cidr_index  = 7
          interface_alias = "v_svcappre_89ab"
          runtime         = "baremetal"
          mac_address     = "52:54:00:04:05:06"
          node_ips        = ["172.16.131.200", "172.16.131.201"]
          vip             = "172.16.131.250"
          tags            = []
          ip_range        = { start_ip = 200, end_ip = 201 }
          nat_dhcp        = { start = "172.16.7.100", end = "172.16.7.199" }
          ports           = {}
        }
      }
    }

    global_pki_map = {
      "svc-app-frontend" = {
        key         = "svc-app-frontend"
        ttl_stage   = "production"
        has_ingress = true
        dns_san     = ["app.production.example.invalid"]
        ou          = ["Provider=kvm", "Env=production", "Owner=example-team", "Project=example-owner", "Runtime=baremetal", "Tag="]
        auth_config = { method = "jwt", path = "jwt" }
        oidc_client = null
      }
      "svc-app-replica" = {
        key         = "svc-app-replica"
        ttl_stage   = "production"
        has_ingress = false
        dns_san     = ["replica.production.example.invalid"]
        ou          = ["Provider=kvm", "Env=production", "Owner=example-team", "Project=example-owner", "Runtime=baremetal", "Tag="]
        auth_config = { method = "jwt", path = "jwt" }
        oidc_client = null
      }
    }

    infrastructure_map = {
      "example-owner-svc-app-frontend" = {
        network = {
          hostonly = {
            bridge_name = "vbr01234567"
            cidr        = "172.16.130.0/24"
            gateway     = "172.16.130.1"
            mtu         = 1450
            name        = "example-owner-svc-app-frontend"
            prefix      = 24
          }
          nat = {
            bridge_name = "vbr01234567-n"
            cidr        = "172.16.6.0/24"
            gateway     = "172.16.6.1"
            mtu         = 1450
            name        = "example-owner-svc-app-frontend-nat"
            prefix      = 24
            stage       = "production"
            dhcp        = { start = "172.16.6.100", end = "172.16.6.199" }
          }
        }
        service_vip_config = { vip = "172.16.130.250", tags = [], ports = {} }
        backend_servers    = [{ ip = "172.16.130.200", name = "example-owner-svc-app-frontend-node-200" }]
        runtime            = "baremetal"
      }
      "example-owner-svc-app-replica" = {
        network = {
          hostonly = {
            bridge_name = "vbr89abcdef"
            cidr        = "172.16.131.0/24"
            gateway     = "172.16.131.1"
            mtu         = 1450
            name        = "example-owner-svc-app-replica"
            prefix      = 24
          }
          nat = {
            bridge_name = "vbr89abcdef-n"
            cidr        = "172.16.7.0/24"
            gateway     = "172.16.7.1"
            mtu         = 1450
            name        = "example-owner-svc-app-replica-nat"
            prefix      = 24
            stage       = "production"
            dhcp        = { start = "172.16.7.100", end = "172.16.7.199" }
          }
        }
        service_vip_config = { vip = "172.16.131.250", tags = [], ports = {} }
        backend_servers    = [{ ip = "172.16.131.200", name = "example-owner-svc-app-replica-node-200" }]
        runtime            = "baremetal"
      }
    }

    target_config = {
      clusters = {
        primary = "example-owner-svc-app-frontend"
        replica = "example-owner-svc-app-replica"
      }
    }

    service_config = {
      primary = {
        primary = true
        nodes = {
          "00" = { ip_suffix = 200, vcpu = 2, ram_size = 2048 }
          "01" = { ip_suffix = 201, vcpu = 2, ram_size = 2048 }
          "02" = { ip_suffix = 202, vcpu = 2, ram_size = 2048 }
        }
      }
      replica = {
        nodes = {
          "00" = { ip_suffix = 200, vcpu = 2, ram_size = 2048 }
          "01" = { ip_suffix = 201, vcpu = 2, ram_size = 2048 }
        }
      }
    }

    host_config = {
      packer_output_root = "../../../packer/output"
      guest_usernames = {
        "example-owner-svc-app-frontend" = "operator"
        "example-owner-svc-app-replica"  = "operator"
      }
    }

    vault_downstream_config = {
      service_vip = "172.16.127.250"
      pki_outputs = {
        vault_downstream_pki_configuration = {
          path = "pki-owner-example-owner"
          leaf_roles = {
            "svc-app-frontend" = {
              id              = "id-1"
              name            = "example-owner-svc-app-frontend"
              allowed_domains = ["app.production.example.invalid"]
            }
            "svc-app-replica" = {
              id              = "id-2"
              name            = "example-owner-svc-app-replica"
              allowed_domains = ["replica.production.example.invalid"]
            }
          }
        }
        vault_bastion_pki_trust_anchors = {
          path        = "/etc/ssl/example-anchors.pem"
          content_b64 = "Y2E="
        }
        vault_downstream_pki_issuer_cert_b64 = "aXNzdWVy"
      }
    }
  }

  assert {
    condition     = output.vault_agent.all_identity_bases["primary"].role_name == "example-owner-svc-app-frontend"
    error_message = "primary role must receive its own leaf PKI role."
  }

  assert {
    condition     = output.vault_agent.all_identity_bases["replica"].role_name == "example-owner-svc-app-replica"
    error_message = "replica role must receive its own leaf PKI role."
  }

  assert {
    condition     = output.compute.topology_cluster.components["primary"].base_image_path == "../../../packer/output/services/ubuntu-26.04/baremetal-app-1.0.0.qcow2"
    error_message = "primary HA nodes must resolve the versioned Packer image path."
  }

  assert {
    condition     = output.compute.topology_cluster.components["replica"].base_image_path == "../../../packer/output/services/ubuntu-26.04/baremetal-app-1.0.0.qcow2"
    error_message = "replica HA nodes must resolve the versioned Packer image path."
  }
}

run "rejects_ambiguous_multiple_primary_roles" {
  command = plan

  variables {
    target_config = {
      clusters = {
        role_a = "example-owner-svc-app-frontend"
        role_b = "example-owner-svc-app-frontend"
      }
    }

    service_config = {
      role_a = {
        primary = true
        nodes   = { "00" = { ip_suffix = 200, vcpu = 2, ram_size = 2048 } }
      }
      role_b = {
        primary = true
        nodes   = { "00" = { ip_suffix = 201, vcpu = 2, ram_size = 2048 } }
      }
    }
  }

  expect_failures = [
    var.service_config,
  ]
}
