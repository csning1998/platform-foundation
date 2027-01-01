mock_provider "vault" {
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
      }
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.platform_spire_child
  values = {
    outputs = {
      foundation_network_global = {
        network_baseline = {
          global_mtu = 1450
        }
      }
      foundation_vault_path = {
        kv_paths = {
          spire = {
            child = {
              cluster_config = "example-owner/spire/child/cluster-config"
            }
          }
        }
      }
      talos_cluster = {
        hostonly_addresses = {
          "00" = "10.0.10.200"
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://10.0.11.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        spire = {
          child = {
            auth_mount = "example-auth"
            role_name  = "example-role"
          }
        }
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["ciliumloadbalancerippools.cilium.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["ciliuml2announcementpolicies.cilium.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["certificates.cert-manager.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["clusterissuers.cert-manager.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["clusterspiffeids.spire.spiffe.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["clusterstaticentries.spire.spiffe.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

override_data {
  target = data.kubernetes_resource.required_crds["clusterfederatedtrustdomains.spire.spiffe.io"]
  values = {
    object = {
      status = {
        conditions = [{ type = "Established", status = "True" }]
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  chart_versions = {
    cert_manager = "v1.21.2"
    spire_crds   = "0.6.1"
  }
}

run "installs_cert_manager_and_spire_crds_and_verifies_required_crds" {
  command = plan

  assert {
    condition     = module.helm_chart_cert_manager.release.name == "cert-manager" && module.helm_chart_cert_manager.release.namespace == "cert-manager"
    error_message = "platform-spire-child-addons must install cert-manager via helm_release in cert-manager."
  }

  assert {
    condition     = helm_release.spire_crds.name == "spire-crds" && helm_release.spire_crds.namespace == "kube-system" && helm_release.spire_crds.create_namespace == false && helm_release.spire_crds.wait == true
    error_message = "platform-spire-child-addons must install spire-crds into kube-system with create_namespace = false and wait = true to avoid pre-creating spire-server."
  }

  assert {
    condition = (
      length(output.required_crds_ready) == 7 &&
      output.required_crds_ready["ciliumloadbalancerippools.cilium.io"] == true &&
      output.required_crds_ready["ciliuml2announcementpolicies.cilium.io"] == true &&
      output.required_crds_ready["certificates.cert-manager.io"] == true &&
      output.required_crds_ready["clusterissuers.cert-manager.io"] == true &&
      output.required_crds_ready["clusterspiffeids.spire.spiffe.io"] == true &&
      output.required_crds_ready["clusterstaticentries.spire.spiffe.io"] == true &&
      output.required_crds_ready["clusterfederatedtrustdomains.spire.spiffe.io"] == true
    )
    error_message = "platform-spire-child-addons must verify all seven Cilium, cert-manager, and SPIRE CRDs are Established before provision-spire-child runs."
  }
}
