mock_provider "vault" {
  alias = "downstream"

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

mock_provider "kubernetes" {}

mock_provider "helm" {}

mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.platform_spire_child
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          spire = {
            parent = { cluster_name = "example-spire-parent" }
            child  = { cluster_name = "example-spire-child" }
          }
        }
        network = {
          spire = {
            child = { vip = "10.0.10.250" }
          }
        }
      }
      foundation_network_global = {
        network_baseline = {
          global_mtu = 1450
        }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          spire = {
            child = {
              cluster_config  = "example-owner/spire/child/cluster"
              parent_attestor = "example-owner/spire/child/parent-attestor"
              registrar       = "example-owner/spire/child/registrar"
              join_token      = "example-owner/spire/child/join-token"
            }
          }
        }
      }
      foundation_identity = {
        owner_code      = "example-owner"
        project_code    = "example-owner"
        repository_name = "example-repo"
        stage_domains   = ["stage.example.internal"]
      }
      foundation_pki = {
        map = {
          spire-child = {
            dns_san = ["spire-child.example.internal"]
            ou      = ["platform"]
          }
        }
      }
      foundation_ssh = {
        known_hosts_paths  = { example-spire-parent = "/tmp/known_hosts" }
        identity_key_paths = { example-spire-parent = "/tmp/id_ed25519" }
      }
      spire_child_endpoints = {
        oidc_vip                    = "10.0.10.251"
        oidc_issuer                 = "https://10.0.10.251"
        agent_vip                   = "10.0.10.252"
        metrics_vip                 = "10.0.10.253"
        kubernetes_jwt_audience     = "example-spire-child"
        kubernetes_operator_group   = "spire-owner-operator"
        spire_parent_operator_group = "example-owner-spire-child-operator"
      }
      talos_cluster = {
        hostonly_addresses = { "00" = "10.0.10.200" }
        bootstrap_node_key = "00"
        volume_mount_path  = "/var/mnt/spire-server"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_spire_child_addons
  values = {
    outputs = {
      cert_manager_release = {
        name      = "cert-manager"
        namespace = "cert-manager"
        version   = "v1.21.2"
      }
      spire_crds_release = {
        name      = "spire-crds"
        namespace = "kube-system"
        version   = "0.6.1"
      }
      required_crds_ready = {
        "certificates.cert-manager.io"                 = true
        "ciliuml2announcementpolicies.cilium.io"       = true
        "ciliumloadbalancerippools.cilium.io"          = true
        "clusterfederatedtrustdomains.spire.spiffe.io" = true
        "clusterissuers.cert-manager.io"               = true
        "clusterspiffeids.spire.spiffe.io"             = true
        "clusterstaticentries.spire.spiffe.io"         = true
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
        node_ip      = "10.0.9.200"
        server_port  = 8081
        ssh_host     = "example-spire-parent-node-00"
      }
      spire_upstream_authority_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_spire_parent
  values = {
    outputs = {
      terraform_operator = {
        "spire-child" = {
          spiffe_path  = "/example-owner/terraform-operator/spire/child"
          wrapper_name = "spire-fetch-example-owner"
        }
        "vault-downstream" = {
          spiffe_path  = "/example-owner/terraform-operator/vault-downstream/frontend"
          wrapper_name = "spire-fetch-example-owner"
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
            auth_mount            = "example-auth"
            role_name             = "example-role"
            wrapper_name          = "example-wrapper"
            cluster_issuer_policy = "example-cluster-issuer-policy"
          }
        }
      }
      spire_child_jwt_auth = {
        mount_path = "example-spire-child-jwt"
        audience   = "vault"
        operators = {
          "example-owner-terraform-operator-cilium-hubble" = {
            spiffe_path = "/example-owner/terraform-operator/cilium/hubble"
            spiffe_id   = "spiffe://example.internal/example-owner/terraform-operator/cilium/hubble"
            policy_name = "example-owner-terraform-operator-cilium-hubble"
          }
        }
        tenants = {}
      }
      spire_node_pki = {
        mount_path = "pki-spire-node"
      }
      vault_downstream_tenants = {
        registry_mount = "registry"
      }
      vault_downstream_external_owners = {}
      vault_downstream_owners = {
        example = {
          operator = {
            role_name     = "example-operator"
            policy_name   = "example-operator-policy"
            spiffe_prefix = "spiffe://example.internal/example/terraform-operator/"
          }
          workload = {
            role_name     = "example-workload"
            policy_name   = "example-workload-policy"
            spiffe_prefix = "spiffe://example.internal/example/"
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
      }
      vault_bastion_pki_trust_anchors = {
        content_b64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUUKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="
      }
      spire_node_pki = {
        ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n"
      }
    }
  }
}

override_data {
  target = data.kubernetes_config_map_v1.root_ca
  values = {
    data = {
      "ca.crt" = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
    }
  }
}

override_data {
  override_during = plan
  target          = data.kubernetes_config_map_v1.spire_bundle
  values = {
    data = {
      "bundle.spiffe" = jsonencode({
        keys = [
          {
            use = "x509-svid"
            x5c = ["MIIB"]
          }
        ]
      })
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  chart_versions = {
    spire_nested           = "0.28.0"
    local_path_provisioner = "0.0.32"
  }
  spire_child_ca_config = {
    subject_country = "TW"
  }
}

run "spire_nested_enforces_utc_and_repository_name" {
  command = plan

  assert {
    condition     = local.spire_nested_values.global.spire.caSubject.organization == "example-repo"
    error_message = "SPIRE Child CA organization must use foundation_identity.repository_name instead of owner_code."
  }

  assert {
    condition     = contains(lookup(local.spire_nested_values["internal-spire-server"], "extraEnv", []), { name = "TZ", value = "UTC" })
    error_message = "internal-spire-server must set TZ=UTC via extraEnv."
  }

  assert {
    condition     = contains(lookup(local.spire_nested_values["upstream-spire-agent"], "extraEnvVars", []), { name = "TZ", value = "UTC" })
    error_message = "upstream-spire-agent must set TZ=UTC via extraEnvVars."
  }

  assert {
    condition     = local.spire_nested_values.global.deleteHooks.enabled == false
    error_message = "spire-nested 0.30.2 pre-delete hooks must be disabled until upstream fixes swapped selectors and missing flags."
  }
}

run "spire_child_oidc_tls_uses_cert_manager_without_state_key" {
  command = plan

  assert {
    condition     = local.spire_nested_values["spiffe-oidc-discovery-provider"].tls.externalSecret.secretName == "spiffe-oidc-discovery-provider-tls"
    error_message = "OIDC discovery provider must mount the cert-manager managed TLS Secret."
  }

  assert {
    condition = (
      contains(keys(local.spire_child_chart), "cert_manager_namespace") &&
      !contains(keys(var.chart_versions), "cilium") &&
      !contains(keys(var.chart_versions), "cert_manager") &&
      !contains(keys(var.chart_versions), "spire_crds") &&
      local.state.platform_spire_child_addons.cert_manager_release.name == "cert-manager" &&
      local.state.platform_spire_child_addons.spire_crds_release.name == "spire-crds" &&
      local.state.platform_spire_child_addons.required_crds_ready["ciliumloadbalancerippools.cilium.io"] == true &&
      local.state.platform_spire_child_addons.required_crds_ready["certificates.cert-manager.io"] == true &&
      local.state.platform_spire_child_addons.required_crds_ready["clusterspiffeids.spire.spiffe.io"] == true &&
      local.state.platform_spire_child_addons.required_crds_ready["clusterstaticentries.spire.spiffe.io"] == true
    )
    error_message = "cert-manager, spire-crds, and all required CRD Established checks must be delivered by platform-spire-child-addons before provision-spire-child plans official kubernetes_manifest resources."
  }

  assert {
    condition     = local.spire_child_controller_manager_class_name == "${local.spire_child_chart.server_namespace}-spire"
    error_message = "registry/platform/spire-child/endpoints must publish controller_manager_class_name so owner ClusterStaticEntry CRs are reconciled."
  }
}

run "workstation_agent_wires_x509pop_and_unified_wrapper" {
  command = plan

  assert {
    condition     = local.workstation_agent_extra_vars.spire_child_x509pop_pki_mount == "pki-spire-node" && local.workstation_agent_extra_vars.spire_child_x509pop_pki_role == "example-owner"
    error_message = "workstation-agent must pass spire_child_x509pop_pki_mount and spire_child_x509pop_pki_role."
  }

  assert {
    condition     = local.workstation_agent_extra_vars.spire_child_x509pop_ca_cert_b64 == base64encode("-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n")
    error_message = "workstation-agent must pass base64-encoded spire_child_x509pop_ca_cert_b64 from security_vault_downstream_pki.spire_node_pki.ca_cert_pem."
  }

  assert {
    condition     = contains(keys(local.workstation_agent_extra_vars), "spire_child_trust_bundle_b64")
    error_message = "workstation-agent must pass base64-encoded spire_child_trust_bundle_b64."
  }

  assert {
    condition     = local.workstation_wrapper_name_map["example-owner-terraform-operator-cilium-hubble"] == "spire-fetch-example-owner" && local.workstation_service_user_map["example-owner-terraform-operator-cilium-hubble"] == "svc-example-owner"
    error_message = "platform owner Child operators must converge onto the shared owner wrapper and service user."
  }

  assert {
    condition     = length(local.workstation_parent_spiffe_paths_map["example-owner-terraform-operator-cilium-hubble"]) == 2 && contains(local.workstation_parent_spiffe_paths_map["example-owner-terraform-operator-cilium-hubble"], "/example-owner/terraform-operator/spire/child")
    error_message = "shared owner wrapper must route Parent operator SPIFFE paths to the Parent socket."
  }

  assert {
    condition     = local.workstation_wrapper_name_map["example"] == "spire-fetch-example" && length(local.workstation_parent_spiffe_paths_map["example"]) == 0
    error_message = "external owner bootstrap operators must keep isolated wrappers with no Parent socket routing."
  }
}

run "spire_parent_registration_passes_operator_spiffe_id" {
  command = plan

  assert {
    condition     = try(local.ansible_extra_vars.provision_spire_child_operator_spiffe_id, null) == local.state.provision_spire_parent.terraform_operator["spire-child"].spiffe_path
    error_message = "spire_parent_registration must pass provision_spire_child_operator_spiffe_id matching the Parent operator spiffe_path to route the dual-socket wrapper to the Parent agent."
  }

  assert {
    condition     = try(local.workstation_agent_extra_vars.vault_operator_spiffe_id, null) == local.state.provision_spire_parent.terraform_operator["spire-child"].spiffe_path
    error_message = "workstation_child_agent must pass vault_operator_spiffe_id matching the Parent operator spiffe_path to make the dual-socket wrapper select the spire-child identity."
  }
}

run "metrics_service_uses_cluster_traffic_policy_and_addons_namespace" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_spire_child_addons
    values = {
      outputs = {
        cert_manager_release = {
          name      = "cert-manager"
          namespace = "custom-cert-manager"
          version   = "v1.21.2"
        }
        spire_crds_release = {
          name      = "spire-crds"
          namespace = "kube-system"
          version   = "0.5.0"
        }
        required_crds_ready = {
          "ciliumloadbalancerippools.cilium.io"  = true
          "certificates.cert-manager.io"         = true
          "clusterspiffeids.spire.spiffe.io"     = true
          "clusterstaticentries.spire.spiffe.io" = true
        }
      }
    }
  }

  assert {
    condition     = kubernetes_service_v1.metrics.spec[0].external_traffic_policy == "Cluster"
    error_message = "metrics LoadBalancer Service must use Cluster externalTrafficPolicy for Cilium L2 Announcement multi-node compatibility."
  }

  assert {
    condition     = local.spire_child_chart.cert_manager_namespace == "custom-cert-manager"
    error_message = "cert_manager_namespace must be read from platform_spire_child_addons.cert_manager_release.namespace."
  }
}
