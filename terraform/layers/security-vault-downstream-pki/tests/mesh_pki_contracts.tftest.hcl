mock_provider "vault" {
  alias = "bastion"
}

mock_provider "vault" {
  alias = "downstream"
}

mock_provider "local" {}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.invalid/api/v4/projects/1/terraform/state"
}

override_data {
  target = data.terraform_remote_state.platform_vault_downstream_frontend
  values = {
    outputs = {
      vault_downstream_endpoint = {
        address      = "https://172.16.127.250:443"
        ca_cert_path = "/etc/pki/ca.crt"
      }
      pki_identity = {
        intermediate_mount_path     = "pki-intermediate"
        intermediate_ca_common_name = "Downstream Intermediate CA"
      }
      listener_identity = {
        common_name = "vault.production.homelab-infra.dev"
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_tenants = {
        registry_mount = "registry"
      }
      vault_downstream_owners = {}
      spire_node_pki = {
        mount_path = "pki-spire-node"
      }
      vault_downstream_operators = {
        vault-downstream = {
          frontend = {
            auth_mount = "platform-foundation-spire-parent-jwt-svid-provider"
            role_name  = "platform-foundation-vault-downstream-frontend"
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_vault_path = {
        owner_code = "platform-foundation"
      }
      foundation_network_global = {
        domain_suffix = "homelab-infra.dev"
        network_baseline = {
          cidr_block = "172.16.128.0/20"
        }
      }
      foundation_pki = {
        map = {
          keycloak-frontend = {
            auth_config = {
              method = "kubernetes"
              path   = "platform-foundation-keycloak-frontend-service-account-token-provider"
            }
            dns_san = ["sso.production.homelab-infra.dev"]
            ou      = ["Provider=kvm"]
          }
          harbor-upstream-frontend = {
            auth_config = {
              method = "kubernetes"
              path   = "platform-foundation-harbor-upstream-frontend-service-account-token-provider"
            }
            dns_san = ["harbor-upstream.production.homelab-infra.dev"]
            ou      = ["Provider=kvm"]
          }
        }
      }
      foundation_clustermesh = {
        members = {
          platform-foundation-cilium-hubble = {
            cluster_name   = "platform-foundation-cilium-hubble"
            cluster_id     = 129
            runtime        = "talos"
            service        = "cilium"
            component      = "hubble"
            vip            = "172.16.129.250"
            pod_cidr       = "10.64.0.0/16"
            service_cidr   = "10.136.0.0/16"
            apiserver_port = 2379
            domain         = "mesh.cilium.io"
          }
        }
      }
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_bastion
  values = {
    data = {
      pki = jsonencode({
        trust_anchors = {
          "root-ec" = "-----BEGIN CERTIFICATE-----\nROOT\n-----END CERTIFICATE-----\n"
        }
        constrained_intermediates = {
          "pki-intermediate-vault-downstream" = {
            mount_path = "pki-intermediate-vault-downstream"
            root_ca_id = "root-ec"
            issuer_certs = {
              "root-ec"   = "-----BEGIN CERTIFICATE-----\nINTER-EC\n-----END CERTIFICATE-----\n"
              "ml-dsa-87" = "-----BEGIN CERTIFICATE-----\nINTER-MLDSA\n-----END CERTIFICATE-----\n"
            }
          }
          "pki-leaf-platform" = {
            mount_path = "pki-leaf-platform"
            root_ca_id = "root-ec"
            issuer_certs = {
              "root-ec" = "-----BEGIN CERTIFICATE-----\nLEAF\n-----END CERTIFICATE-----\n"
            }
          }
        }
      })
      vault = jsonencode({
        listener_ca_cert_pem = "-----BEGIN CERTIFICATE-----\nLISTENER\n-----END CERTIFICATE-----\n"
      })
    }
  }
}

override_data {
  target = data.vault_generic_secret.registry_platform_network_allocation
  values = {
    data = {
      stage_domains = jsonencode(["production.homelab-infra.dev"])
    }
  }
}

override_resource {
  target = module.vault_pki_setup.vault_mount.pki_issuer
  values = {
    path     = "pki-intermediate"
    accessor = "pki_mock_accessor"
  }
}

override_resource {
  target = module.vault_pki_setup.vault_pki_secret_backend_intermediate_set_signed.pki_issuer_set
  values = {
    imported_issuers = ["issuer-ec384-mock"]
  }
}

override_resource {
  target = module.vault_pki_setup.vault_pki_secret_backend_root_sign_intermediate.pki_issuer_signed
  values = {
    certificate = "-----BEGIN CERTIFICATE-----\nDOWNSTREAM-INTER\n-----END CERTIFICATE-----\n"
  }
}

override_resource {
  target = vault_pki_secret_backend_root_sign_intermediate.downstream_ml_dsa
  values = {
    certificate = "-----BEGIN CERTIFICATE-----\nDOWNSTREAM-MLDSA\n-----END CERTIFICATE-----\n"
  }
}

override_resource {
  target = vault_pki_secret_backend_intermediate_set_signed.downstream_ml_dsa
  values = {
    imported_issuers = ["issuer-mldsa87-mock"]
  }
}

override_resource {
  target = vault_pki_secret_backend_intermediate_set_signed.mesh
  values = {
    imported_issuers = ["issuer-mesh-mock"]
  }
}

run "mesh_role_allows_loopback_ip_sans_and_cilium_cluster_name_cns" {
  command = plan

  assert {
    condition     = vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allow_ip_sans == true
    error_message = "ClusterMesh server certificates unconditionally include loopback IP SANs 127.0.0.1 and ::1."
  }

  assert {
    condition     = contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "admin-cilium-hubble") && contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "local-cilium-hubble") && contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "remote-cilium-hubble")
    error_message = "ClusterMesh PKI role must allow admin/local/remote CNs derived from the <=32-character Cilium cluster name (service-component)."
  }

  assert {
    condition     = contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "clustermesh-apiserver.kube-system.svc") && contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "*.mesh.cilium.io")
    error_message = "ClusterMesh PKI role must allow apiserver DNS SANs."
  }

  assert {
    condition = (
      contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "*.cilium-hubble.hubble-grpc.cilium.io") &&
      contains(vault_pki_secret_backend_role.mesh["platform-foundation-cilium-hubble"].allowed_domains, "*.hubble-relay.cilium.io")
    )
    error_message = "ClusterMesh PKI role must allow wildcard Hubble gRPC and relay CNs because allow_subdomains is false."
  }
}

run "sub_intermediates_pin_default_ec_issuer_ref" {
  command = plan

  assert {
    condition     = vault_pki_secret_backend_root_sign_intermediate.mesh.issuer_ref == "default"
    error_message = "pki-mesh must sign from issuer_ref = \"default\" (EC P-384) to stay chained under the published EC issuing CA."
  }

  assert {
    condition     = alltrue([for r in vault_pki_secret_backend_root_sign_intermediate.intermediate : r.issuer_ref == "default"])
    error_message = "Owner and SPIRE node sub-intermediates must sign from issuer_ref = \"default\"."
  }

  assert {
    condition     = alltrue([for r in vault_pki_secret_backend_root_sign_intermediate.leaf : r.issuer_ref == "default"])
    error_message = "Per-service leaf sub-intermediates must sign from issuer_ref = \"default\"."
  }
}
