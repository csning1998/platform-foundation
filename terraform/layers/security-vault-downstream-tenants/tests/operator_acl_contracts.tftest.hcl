mock_provider "vault" {
  alias           = "bastion"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        prod_vault_root_token = "mock-root-token"
      }
    }
  }
}

mock_provider "vault" {
  alias           = "downstream"
  override_during = plan
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_pki = {
        map = {}
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        credential_paths = {
          cilium          = { hubble = "example-owner/cilium/hubble" }
          harbor-upstream = { frontend = "example-owner/harbor-upstream/frontend" }
          keycloak        = { frontend = "example-owner/keycloak/frontend" }
          spire           = { child = "example-owner/spire/child" }
        }
        kv_paths = {
          vault-downstream = {
            frontend = { init = "example-owner/vault-downstream/frontend/init" }
          }
          spire = {
            parent = { join_token = "example-owner/spire/parent/join-token" }
            child = {
              registrar  = "example-owner/spire/child/registrar"
              join_token = "example-owner/spire/child/join-token"
            }
          }
          cilium = {
            hubble = { cluster_config = "example-owner/cilium/hubble/cluster" }
          }
          harbor-upstream = {
            frontend = {
              app   = "example-owner/harbor-upstream/frontend/app"
              robot = "example-owner/harbor-upstream/frontend/robot"
            }
          }
          keycloak = {
            frontend = { app = "example-owner/keycloak/frontend/app" }
          }
        }
        oidc_client_base_path = "example-owner/keycloak/frontend/oidc-client"
        oidc_client_paths = {
          harbor_upstream_frontend = "example-owner/keycloak/frontend/oidc-client/harbor-upstream-frontend"
        }
        addon_paths = {
          hubble_ui = "example-owner/cilium/hubble/addon/hubble-ui"
        }
      }
      foundation_external_owners = {
        quotas = {
          "opgitlab" = {
            services   = ["gitlab", "harbor"]
            cidr_index = { first = 140, last = 153 }
          }
          "platform-observability" = {
            services   = ["observability", "host-log-rendezvous"]
            cidr_index = { first = 155, last = 162 }
          }
        }
      }
      foundation_network_global = {
        network_baseline = {
          cidr_block       = "172.16.0.0/16"
          cidr_subnet_bits = 8
          cidr_nat_offset  = 128
        }
      }
      foundation_topology = {
        identity = {
          spire = {
            child = { cluster_name = "example-owner-spire-child" }
          }
          vault-downstream = {
            frontend = { cluster_name = "example-owner-vault-downstream-frontend" }
          }
          cilium = {
            hubble = { cluster_name = "example-owner-cilium-hubble" }
          }
          harbor-upstream = {
            frontend = { cluster_name = "example-owner-harbor-upstream-frontend" }
          }
          keycloak = {
            frontend = { cluster_name = "example-owner-keycloak-frontend" }
          }
          haproxy = {
            frontend = { cluster_name = "example-owner-haproxy-frontend" }
          }
        }
        network = {}
        infrastructure = {
          "example-owner-haproxy-frontend" = {
            service_vip_config = {
              ports = {
                stats = { frontend_port = 8404 }
              }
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
      vault_downstream_endpoint = {
        address      = "https://172.16.127.250:443"
        ca_cert_path = "variables.tf"
        service_vip  = "172.16.127.250"
        api_port     = 443
      }
      listener_identity = {
        common_name = "vault.example.internal"
      }
      generic_cluster = {
        node_ips = ["172.16.127.200"]
      }
      talos_cluster = {
        enabled            = false
        hostonly_addresses = null
      }
      pki_identity = {
        intermediate_mount_path = "pki-intermediate"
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
      spire_oidc = {
        auth_backend_path     = "example-owner-spire-parent-jwt-svid-provider"
        discovery_url         = "https://172.16.125.200:8443"
        discovery_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nMIIE\n-----END CERTIFICATE-----\n"
      }
      generic_cluster = {
        node_exporter_targets = { ips = ["172.16.125.200"] }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.provision_spire_parent
  values = {
    outputs = {
      terraform_operator = {
        "vault-downstream" = {
          cluster_name = "example-owner-vault-downstream-frontend"
          role_name    = "example-owner-terraform-operator-vault-downstream-frontend"
          spiffe_path  = "/example-owner/terraform-operator/vault-downstream-frontend"
          server       = "parent"
        }
        "spire-child" = {
          cluster_name = "example-owner-spire-child"
          role_name    = "example-owner-terraform-operator-spire-child"
          spiffe_path  = "/example-owner/terraform-operator/spire-child"
          server       = "parent"
          service      = "spire"
          component    = "child"
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_haproxy_frontend
  values = {
    outputs = {
      node_exporter_targets = { ips = ["172.16.131.200"] }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
  tenants = {
    "harbor-upstream-frontend" = {
      issuer        = "child"
      workload      = { service = "harbor-upstream", component = "frontend" }
      kv_read_paths = ["harbor-upstream/frontend/app"]
      pki_roles     = ["harbor-upstream-frontend"]
    }
  }
}

run "operator_policy_allows_kubernetes_auth_mounts" {
  command = plan

  plan_options {
    target = [vault_policy.operator]
  }

  assert {
    condition = contains(
      keys(jsondecode(vault_policy.operator.policy).path),
      "sys/auth/kubernetes/*"
    )
    error_message = "Operator policy must grant sys/auth/kubernetes/* to mount RKE2 Kubernetes auth backends."
  }

  assert {
    condition = contains(
      lookup(
        lookup(jsondecode(vault_policy.operator.policy).path, "sys/auth/kubernetes/*", { capabilities = [] }),
        "capabilities",
        []
      ),
      "sudo"
    )
    error_message = "Operator policy must grant sudo on sys/auth/kubernetes/* for Vault 2.2.0 auth mount management."
  }

  assert {
    condition = contains(
      keys(jsondecode(vault_policy.operator.policy).path),
      "sys/mounts/auth/kubernetes/*"
    )
    error_message = "Operator policy must grant sys/mounts/auth/kubernetes/* for Vault 2.2.0 auth mount tuning."
  }

  assert {
    condition = contains(
      keys(jsondecode(vault_policy.operator.policy).path),
      "auth/kubernetes/*"
    )
    error_message = "Operator policy must grant auth/kubernetes/* for RKE2 Kubernetes auth configuration."
  }

  assert {
    condition = contains(
      keys(jsondecode(vault_policy.operator.policy).path),
      "identity/group/name/*"
    )
    error_message = "Operator policy must grant identity/group/name/* so vault_identity_group can look up groups by name."
  }
}

run "cilium_operator_grants_mesh_cluster_issuer_policy" {
  command = plan

  plan_options {
    target = [
      vault_policy.workload,
      vault_policy.component_operator,
    ]
  }

  assert {
    condition     = contains(keys(vault_policy.workload), "example-owner-cilium-hubble-mesh-cluster-issuer")
    error_message = "workload policies must declare example-owner-cilium-hubble-mesh-cluster-issuer for pki-mesh signing."
  }

  assert {
    condition     = contains(keys(vault_policy.workload), "example-owner-spire-child-cluster-issuer")
    error_message = "workload policies must declare example-owner-spire-child-cluster-issuer for SPIRE Child OIDC TLS."
  }

  assert {
    condition = contains(
      lookup(
        lookup(
          lookup(jsondecode(vault_policy.component_operator["cilium"].policy).path, "auth/example-owner-cilium-hubble-*", { allowed_parameters = {} }),
          "allowed_parameters",
          {}
        ),
        "token_policies",
        []
      ),
      "example-owner-cilium-hubble-mesh-cluster-issuer"
    )
    error_message = "Cilium operator policy must allow assigning example-owner-cilium-hubble-mesh-cluster-issuer on auth/example-owner-cilium-hubble-*."
  }
}

run "keycloak_operator_allows_opgitlab_oidc_client_writes" {
  command = plan

  plan_options {
    target = [vault_policy.component_operator]
  }

  assert {
    condition = contains(
      keys(jsondecode(vault_policy.component_operator["keycloak"].policy).path),
      "secret/data/opgitlab/keycloak/frontend/oidc-client/*"
    )
    error_message = "Keycloak operator policy must grant write access to secret/data/opgitlab/keycloak/frontend/oidc-client/* for opgitlab OIDC clients."
  }
}

run "registry_vault_endpoints_publishes_talos_node_ips" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_vault_downstream_frontend
    values = {
      outputs = {
        vault_downstream_endpoint = {
          address      = "https://172.16.127.250:443"
          ca_cert_path = "variables.tf"
          service_vip  = "172.16.127.250"
          api_port     = 443
        }
        listener_identity = {
          common_name = "vault.example.internal"
        }
        generic_cluster = {
          node_ips = null
        }
        talos_cluster = {
          enabled = true
          hostonly_addresses = {
            "00" = "172.16.127.200"
          }
        }
        pki_identity = {
          intermediate_mount_path = "pki-intermediate"
        }
      }
    }
  }

  plan_options {
    target = [vault_kv_secret_v2.registry_vault_downstream_endpoints]
  }

  assert {
    condition     = jsondecode(vault_kv_secret_v2.registry_vault_downstream_endpoints.data_json).node_ips == ["172.16.127.200"]
    error_message = "registry/platform/vault-downstream/endpoints must publish Talos hostonly_addresses as node_ips when generic_cluster.node_ips is null."
  }
}

run "component_operators_allow_scoped_spire_node_pki_issuance" {
  command = plan

  plan_options {
    target = [vault_policy.component_operator]
  }

  assert {
    condition = (
      lookup(
        lookup(jsondecode(vault_policy.component_operator["spire-child"].policy).path, "pki-spire-node/issue/example-owner", { capabilities = [] }),
        "capabilities",
        []
      ) == ["create", "update"] &&
      lookup(
        lookup(jsondecode(vault_policy.component_operator["spire-child"].policy).path, "pki-spire-node/issue/example-owner", { allowed_parameters = {} }),
        "allowed_parameters",
        {}
        ) == {
        "common_name" = ["example-owner-workstation.*"]
        "ttl"         = ["720h"]
        "*"           = []
      }
    )
    error_message = "spire-child operator policy must grant pki-spire-node/issue/example-owner restricted to example-owner-workstation.* and ttl 720h."
  }

  assert {
    condition = (
      lookup(
        lookup(jsondecode(vault_policy.component_operator["harbor-upstream"].policy).path, "pki-spire-node/issue/example-owner", { capabilities = [] }),
        "capabilities",
        []
      ) == ["create", "update"] &&
      lookup(
        lookup(jsondecode(vault_policy.component_operator["harbor-upstream"].policy).path, "pki-spire-node/issue/example-owner", { allowed_parameters = {} }),
        "allowed_parameters",
        {}
        ) == {
        "common_name" = ["example-owner-harbor-upstream-frontend.*"]
        "ttl"         = ["720h"]
        "*"           = []
      }
    )
    error_message = "harbor-upstream operator policy must grant pki-spire-node/issue/example-owner restricted to example-owner-harbor-upstream-frontend.* and ttl 720h."
  }

  assert {
    condition = (
      lookup(
        lookup(jsondecode(vault_policy.component_operator["keycloak"].policy).path, "pki-spire-node/issue/example-owner", { capabilities = [] }),
        "capabilities",
        []
      ) == ["create", "update"] &&
      lookup(
        lookup(jsondecode(vault_policy.component_operator["keycloak"].policy).path, "pki-spire-node/issue/example-owner", { allowed_parameters = {} }),
        "allowed_parameters",
        {}
        ) == {
        "common_name" = ["example-owner-keycloak-frontend.*"]
        "ttl"         = ["720h"]
        "*"           = []
      }
    )
    error_message = "keycloak operator policy must grant pki-spire-node/issue/example-owner restricted to example-owner-keycloak-frontend.* and ttl 720h."
  }

  assert {
    condition = !contains(
      keys(jsondecode(vault_policy.component_operator["cilium"].policy).path),
      "pki-spire-node/issue/example-owner"
    )
    error_message = "cilium operator policy must not grant pki-spire-node/issue/example-owner."
  }
}

run "metrics_reader_allows_self_renewal_with_safe_renew_window" {
  command = plan

  plan_options {
    target = [
      vault_policy.metrics_reader,
      vault_token.observability_vault_metrics,
    ]
  }

  assert {
    condition = (
      lookup(lookup(jsondecode(vault_policy.metrics_reader.policy).path, "auth/token/lookup-self", {}), "capabilities", []) == ["read"] &&
      lookup(lookup(jsondecode(vault_policy.metrics_reader.policy).path, "auth/token/renew-self", {}), "capabilities", []) == ["update"]
    )
    error_message = "platform-metrics-reader policy must grant auth/token/lookup-self and auth/token/renew-self when no_default_policy is true."
  }

  assert {
    condition     = vault_token.observability_vault_metrics.renew_min_lease >= 1296000
    error_message = "observability_vault_metrics renew_min_lease must be at least 1296000s (15 days) to renew during routine applies."
  }
}
