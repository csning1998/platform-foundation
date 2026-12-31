mock_provider "vault" {
  alias           = "bastion"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTcyLjE2LjEyNy4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
      }
    }
  }
}

mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "talos" {}
mock_provider "local" {}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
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
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_vault_downstream_frontend
  values = {
    outputs = {
      runtime = {
        name              = "talos"
        kubernetes_native = true
      }
      vault_downstream_endpoint = {
        address      = "https://172.16.127.250:443"
        service_vip  = "172.16.127.250"
        api_port     = 443
        ca_cert_path = "/tmp/listener-ca-chain.crt"
      }
      listener_identity = {
        common_name  = "vault.example.internal"
        dns_names    = ["vault.example.internal"]
        ip_addresses = ["172.16.127.250", "172.16.127.200"]
      }
      talos_cluster = {
        enabled            = true
        hostonly_addresses = { "00" = "172.16.127.200" }
        bootstrap_node_key = "00"
        volume_mount_path  = "/var/mnt/vault-raft"
        cluster_issuer = {
          name            = "vault-pki-issuer"
          namespace       = "cert-manager"
          auth_path       = "kubernetes-vault-downstream"
          role_name       = "cert-manager-issuer"
          pki_mount_path  = "pki-leaf-platform"
          pki_role_name   = "example-vault-downstream-frontend"
          service_account = "cert-manager"
          audience        = "https://172.16.127.250:6443"
        }
        vault_workload = {
          namespace       = "vault-downstream"
          service_account = "vault"
        }
        transit_unseal = {
          address    = "https://172.16.126.10:8200"
          auth_path  = "kubernetes-vault-downstream"
          role_name  = "example-vault-downstream-frontend-transit-unseal"
          audience   = "https://172.16.127.250:6443"
          mount_path = "transit-unseal"
          key_name   = "example-owner-vault-downstream"
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_vault_downstream_operators
  values = {
    outputs = {
      runtime = {
        name              = "talos"
        kubernetes_native = true
      }
      cert_manager_release = {
        name      = "cert-manager"
        namespace = "cert-manager"
        version   = "v1.21.2"
      }
      required_crds_ready = {
        "certificates.cert-manager.io"   = true
        "clusterissuers.cert-manager.io" = true
      }
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_bastion
  values = {
    data = {
      vault = jsonencode({
        endpoint             = "https://172.16.126.10:8200"
        listener_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMOCK-BASTION-CA\n-----END CERTIFICATE-----\n"
      })
    }
  }
}

override_data {
  override_during = plan
  target          = data.kubernetes_config_map_v1.root_ca
  values = {
    data = {
      "ca.crt" = "-----BEGIN CERTIFICATE-----\nCLUSTER-INSTANCE-A\n-----END CERTIFICATE-----\n"
    }
  }
}

override_module {
  target = module.manifest_vault_token_reviewer[0]
  outputs = {
    auth_config = {
      auth_path = "kubernetes-vault-downstream"
    }
  }
}

override_module {
  target = module.manifest_cluster_issuer[0]
  outputs = {
    cluster_issuer = {
      name  = "vault-pki-issuer"
      kind  = "ClusterIssuer"
      group = "cert-manager.io"
    }
  }
}

override_module {
  target = module.manifest_certificate[0]
  outputs = {
    certificate = {
      name        = "vault-listener-tls"
      secret_name = "vault-listener-tls"
    }
  }
}

override_module {
  target = module.helm_chart_local_path_provisioner[0]
  outputs = {
    storage_class = {
      name = "local-path"
    }
  }
}

override_module {
  target = module.helm_chart_vault[0]
  outputs = {
    listener_names = {
      service_domain = "vault-downstream.svc.cluster.local"
      dns_names      = ["vault.vault-downstream.svc.cluster.local"]
    }
    vault_servers = {
      namespace = "vault-downstream"
      pods      = ["vault-0"]
      container = "vault"
      release   = "vault-1"
      seal      = "transit"
    }
  }
}

override_module {
  target = module.vault_bootstrap[0]
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  helm_chart_version = {
    local_path_provisioner = "0.0.37"
    vault                  = "0.34.1"
  }
  vault_config = {
    storage_size = "5Gi"
  }
}

run "consumes_operators_layer_and_derives_deterministic_cluster_instance_id" {
  command = plan

  assert {
    condition     = output.talos_cluster.enabled == true
    error_message = "Talos runtime must enable talos_cluster output."
  }

  assert {
    condition     = output.talos_cluster.cluster_instance_id == sha256("-----BEGIN CERTIFICATE-----\nCLUSTER-INSTANCE-A\n-----END CERTIFICATE-----")
    error_message = "cluster_instance_id must deterministically hash the trimmed cluster root CA certificate."
  }

  assert {
    condition     = local.vault_cluster_instance_id == output.talos_cluster.cluster_instance_id
    error_message = "local.vault_cluster_instance_id must match talos_cluster.cluster_instance_id."
  }
}

run "rotates_cluster_instance_id_on_greenfield_rebuild" {
  command = plan

  override_data {
    override_during = plan
    target          = data.kubernetes_config_map_v1.root_ca
    values = {
      data = {
        "ca.crt" = "-----BEGIN CERTIFICATE-----\nCLUSTER-INSTANCE-B-GREENFIELD\n-----END CERTIFICATE-----\n"
      }
    }
  }

  assert {
    condition     = output.talos_cluster.cluster_instance_id == sha256("-----BEGIN CERTIFICATE-----\nCLUSTER-INSTANCE-B-GREENFIELD\n-----END CERTIFICATE-----")
    error_message = "Greenfield rebuild with a new cluster root CA must produce a distinct cluster_instance_id."
  }

  assert {
    condition     = output.talos_cluster.cluster_instance_id != sha256("-----BEGIN CERTIFICATE-----\nCLUSTER-INSTANCE-A\n-----END CERTIFICATE-----")
    error_message = "Rebuilt cluster_instance_id must differ from the destroyed prior cluster fingerprint."
  }
}

run "skips_talos_resources_on_vm_runtime" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_frontend
    values = {
      outputs = {
        runtime = {
          name              = "ubuntu"
          kubernetes_native = false
        }
        vault_downstream_endpoint = {
          address      = "https://172.16.127.250:443"
          service_vip  = "172.16.127.250"
          api_port     = 443
          ca_cert_path = "/tmp/listener-ca-chain.crt"
        }
        listener_identity = {
          common_name  = "vault.example.internal"
          dns_names    = ["vault.example.internal"]
          ip_addresses = ["172.16.127.250", "172.16.127.200"]
        }
        talos_cluster = {
          enabled            = false
          hostonly_addresses = null
          bootstrap_node_key = null
          volume_mount_path  = null
          cluster_issuer     = null
          vault_workload     = null
          transit_unseal     = null
        }
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_operators
    values = {
      outputs = {
        runtime = {
          name              = "ubuntu"
          kubernetes_native = false
        }
        cert_manager_release = null
        required_crds_ready  = {}
      }
    }
  }

  assert {
    condition     = output.talos_cluster.enabled == false && output.talos_cluster.cluster_instance_id == null
    error_message = "VM runtime must leave talos_cluster disabled with a null cluster_instance_id."
  }
}

run "rejects_missing_operator_crd_readiness" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_operators
    values = {
      outputs = {
        runtime = {
          name              = "talos"
          kubernetes_native = true
        }
        cert_manager_release = null
        required_crds_ready  = {}
      }
    }
  }

  expect_failures = [
    terraform_data.talos_inputs_validation[0]
  ]
}
