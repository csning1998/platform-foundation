mock_provider "vault" {
  alias           = "downstream"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        content_b64                  = "Y2x1c3RlcnM6CiAgLSBjbHVzdGVyOgogICAgICBzZXJ2ZXI6IGh0dHBzOi8vMTAuMC4xMC4yNTA6NjQ0MwogICAgICBjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YTogUVVFRQp1c2VyczoKICAtIHVzZXI6CiAgICAgIGNsaWVudC1jZXJ0aWZpY2F0ZS1kYXRhOiBRVUVFCiAgICAgIGNsaWVudC1rZXktZGF0YTogUVVFRQo="
        talos_ca_certificate_b64     = "QUFF"
        talos_client_certificate_b64 = "QUFF"
        talos_client_key_b64         = "QUFF"
        username_puller              = "robot$puller"
        password_puller              = "mock-pass" # gitleaks:allow
      }
    }
  }
}

mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "talos" {}

override_data {
  target = data.terraform_remote_state.platform_cilium_hubble
  values = {
    outputs = {
      talos_cluster = {
        hostonly_addresses = { "00" = "10.0.10.200" }
        cluster_issuer = {
          name            = "vault-issuer"
          role_name       = "cilium-hubble"
          vault_role_name = "cilium-hubble"
          policy_name     = "cilium-hubble-issuer"
          namespace       = "cert-manager"
          service_account = "cert-manager"
          auth_path       = "cilium-hubble"
          pki_mount_path  = "pki-intermediate"
          issue_path      = "pki-intermediate/sign/cilium-hubble"
        }
        mesh_cluster_issuer = {
          name            = "platform-mesh-issuer"
          namespace       = "cert-manager"
          service_account = "platform-mesh-issuer"
          auth_role_name  = "cilium-hubble-mesh"
          pki_role_name   = "cilium-hubble"
          pki_mount_path  = "pki-mesh"
          issue_path      = "sign"
          auth_path       = "cilium-hubble"
        }
        external_secrets = {
          kv_mount_path   = "secret"
          kv_paths        = ["example-owner/addons/hubble-ui"]
          role_name       = "cilium-hubble-es"
          policy_name     = "cilium-hubble-es"
          namespace       = "external-secrets"
          service_account = "external-secrets"
        }
      }
      hubble_tls_certificates = {}
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_cilium_hubble_operators
  values = {
    outputs = {
      required_crds_ready = {
        "ciliumloadbalancerippools.cilium.io"        = true
        "ciliuml2announcementpolicies.cilium.io"     = true
        "certificates.cert-manager.io"               = true
        "clusterissuers.cert-manager.io"             = true
        "clustersecretstores.external-secrets.io"    = true
        "externalsecrets.external-secrets.io"        = true
        "ocirepositories.source.toolkit.fluxcd.io"   = true
        "helmrepositories.source.toolkit.fluxcd.io"  = true
        "kustomizations.kustomize.toolkit.fluxcd.io" = true
      }
      flux_bootstrap = null
      flux = {
        host                = "harbor.example.internal"
        chart_repository    = "oci://harbor.example.internal/helm-charts"
        manifest_repository = "oci://harbor.example.internal/flux-example-owner/cilium/hubble"
        version             = "2.20.0"
        namespace           = "flux-system"
        enabled_controllers = ["helm-controller", "kustomize-controller", "source-controller"]
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.foundation_libvirt_resources
  values = {
    outputs = {
      foundation_topology = {
        identity = {
          cilium = {
            hubble = { cluster_name = "example-cilium-hubble" }
          }
        }
        network = {
          cilium = {
            hubble = { cidr_block = "172.16.129.0/24" }
          }
        }
        infrastructure = {
          example-cilium-hubble = {
            runtime = "talos"
            service_vip_config = {
              vip   = "172.16.129.250"
              tags  = []
              ports = {}
            }
            backend_servers = []
          }
          example-keycloak = {
            runtime = "talos"
            service_vip_config = {
              vip   = "172.16.130.250"
              tags  = []
              ports = { https = { frontend_port = 443, backend_port = 443 } }
            }
            backend_servers = [{ name = "node-00", ip = "172.16.130.200" }]
          }
        }
        kubernetes_native_runtimes = ["talos", "rke2"]
      }
      foundation_network_global = {
        network_baseline = { host_vip_offset = 250 }
      }
      foundation_pki = {
        map = {
          cilium-hubble = { dns_san = ["cilium-hubble.example.internal"] }
        }
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          cilium = {
            hubble = { cluster_config = "example-owner/cilium/hubble/cluster" }
          }
          harbor-upstream = {
            frontend = { robot = "example-owner/harbor-upstream/frontend/robot" }
          }
        }
      }
      foundation_external_owners = {
        quotas = {
          obs = {
            services        = ["observability"]
            cidr_index      = { first = 155, last = 156 }
            cidr_blocks     = ["172.16.155.0/24", "172.16.156.0/24"]
            nat_cidr_blocks = ["172.16.31.0/24", "172.16.32.0/24"]
          }
        }
      }
      foundation_clustermesh = {
        exclude_tag    = "clustermesh-excluded"
        apiserver_port = 32379
        members        = {}
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_url          = "https://172.16.127.250:443"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        cilium = {
          hubble = {
            auth_mount   = "example-auth"
            role_name    = "example-role"
            wrapper_name = "example-wrapper"
          }
        }
      }
      foundation_vault_path = {
        kv_paths = {
          harbor-upstream = {
            frontend = { robot = "example-owner/harbor-upstream/frontend/robot" }
          }
        }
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

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
}

run "four_layer_owner_guardrails_and_renamed_output" {
  command = plan

  assert {
    condition     = kubernetes_namespace_v1.platform_lb.metadata[0].name == "example-owner-l2-announcement"
    error_message = "Platform L2 namespace must be <owner_code>-l2-announcement."
  }

  assert {
    condition     = contains(keys(local.l2_announcement_label), "platform.io/l2-announcement-owner")
    error_message = "L2 announcement label key must be platform.io/l2-announcement-owner."
  }

  assert {
    condition     = contains(keys(local.owner_l2_quotas), "obs") && length(local.owner_admission_policies["obs"].service_validations) >= 3
    error_message = "Each approved external owner must have 4-layer L2 admission guardrails including externalIPs, selector, and CIDR CEL checks."
  }

  assert {
    condition = (
      strcontains(local.owner_admission_policies["obs"].service_validations[2].expression, "io.cilium/lb-ipam-ips") &&
      strcontains(local.owner_admission_policies["obs"].service_validations[2].expression, "lbipam.cilium.io/ips")
    )
    error_message = "Service admission CEL must validate both io.cilium/lb-ipam-ips and lbipam.cilium.io/ips annotations against approved owner CIDRs."
  }

  assert {
    condition     = output.cilium_l2_announcement_service_vips["example-keycloak"] == "172.16.130.250"
    error_message = "Output must be renamed to cilium_l2_announcement_service_vips."
  }

  assert {
    condition     = local.clustermesh_apiserver_vip == "172.16.129.252"
    error_message = "ClusterMesh apiserver VIP must be allocated at host_vip_offset + 2."
  }

  assert {
    condition     = output.flux_pull_secret == null
    error_message = "flux_pull_secret output must be null when flux_config is omitted."
  }
}

run "wires_core_v1_write_only_flux_pull_secret_when_day0_flux_enabled" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_cilium_hubble_operators
    values = {
      outputs = {
        required_crds_ready = {
          "ciliumloadbalancerippools.cilium.io"        = true
          "ciliuml2announcementpolicies.cilium.io"     = true
          "certificates.cert-manager.io"               = true
          "clusterissuers.cert-manager.io"             = true
          "clustersecretstores.external-secrets.io"    = true
          "externalsecrets.external-secrets.io"        = true
          "ocirepositories.source.toolkit.fluxcd.io"   = true
          "helmrepositories.source.toolkit.fluxcd.io"  = true
          "kustomizations.kustomize.toolkit.fluxcd.io" = true
        }
        flux_bootstrap = {
          namespace            = "flux-system"
          repository_name      = "cilium-hubble-manifests"
          oci_url              = "oci://harbor.example.internal/flux-example-owner/cilium/hubble"
          artifact_tag         = "v1"
          interval             = "5m"
          auth_secret_name     = "harbor-upstream-oci-auth"
          helm_repository_name = "harbor-upstream-charts"
          helm_repository_url  = "oci://harbor.example.internal/helm-charts"
          cluster_vars_name    = "cluster-vars"
          ca_secret_name       = "oci-registry-ca"
          ca_cert_pem          = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
          cluster_vars = {
            CLUSTER_NAME    = "example-cilium-hubble"
            OWNER_CODE      = "example-owner"
            VAULT_URL       = "https://172.16.127.250:443"
            HARBOR_HOST     = "harbor.example.internal"
            HUBBLE_HOSTNAME = "hubble.cilium-hubble.example.internal"
            CLUSTERMESH_VIP = "172.16.129.252"
          }
          kustomizations = {
            operators = {
              path          = "./operators"
              prune         = true
              common_labels = { "platform.io/flux-unit" = "operators" }
              depends_on    = []
            }
            workloads = {
              path          = "./workloads"
              prune         = true
              common_labels = { "platform.io/flux-unit" = "workloads" }
              depends_on    = ["operators"]
            }
          }
        }
        flux = {
          host                = "harbor.example.internal"
          chart_repository    = "oci://harbor.example.internal/helm-charts"
          manifest_repository = "oci://harbor.example.internal/flux-example-owner/cilium/hubble"
          version             = "2.20.0"
          namespace           = "flux-system"
          enabled_controllers = ["helm-controller", "kustomize-controller", "source-controller"]
        }
      }
    }
  }

  assert {
    condition     = kubernetes_secret_v1.flux_harbor_auth[0].type == "kubernetes.io/dockerconfigjson" && kubernetes_secret_v1.flux_harbor_auth[0].data_wo_revision == 1
    error_message = "Layer 2 must provision the core v1 dockerconfigjson pull Secret via write-only data_wo."
  }

  assert {
    condition     = output.flux_pull_secret.namespace == "flux-system" && output.flux_pull_secret.auth_secret_name == "harbor-upstream-oci-auth" && output.flux_pull_secret.auth_secret_revision == 1
    error_message = "flux_pull_secret output must report the write-only pull Secret coordinates."
  }

  assert {
    condition     = kubernetes_config_map_v1.flux_cluster_vars[0].metadata[0].name == "cluster-vars" && kubernetes_secret_v1.flux_oci_ca[0].metadata[0].name == "oci-registry-ca"
    error_message = "provision-cilium-hubble must provision cluster-vars ConfigMap and oci-registry-ca Secret before Flux reconciliation."
  }

  assert {
    condition     = kubernetes_manifest.flux_oci_repository[0].manifest.kind == "OCIRepository" && kubernetes_manifest.flux_helm_repository[0].manifest.kind == "HelmRepository" && length(keys(kubernetes_manifest.flux_kustomization)) == 2
    error_message = "provision-cilium-hubble must reconcile OCIRepository, HelmRepository, and both Kustomization resources via kubernetes_manifest after Layer 2 CRDs are Established."
  }

  assert {
    condition     = kubernetes_manifest.flux_helm_repository[0].manifest.spec.secretRef.name == "harbor-upstream-oci-auth" && kubernetes_manifest.flux_kustomization["workloads"].manifest.spec.dependsOn[0].name == "operators"
    error_message = "HelmRepository must reference the Harbor pull Secret and workloads Kustomization must depend on operators."
  }
}

run "issues_hubble_tls_certificates_from_mesh_cluster_issuer" {
  command = apply

  override_resource {
    target = module.manifest_cluster_issuer.kubernetes_manifest.cluster_issuer
    values = {
      object = {
        metadata = { name = "platform-cluster-issuer" }
      }
    }
  }

  override_resource {
    target = module.manifest_mesh_cluster_issuer.kubernetes_manifest.cluster_issuer
    values = {
      object = {
        metadata = { name = "platform-mesh-issuer" }
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.platform_cilium_hubble
    values = {
      outputs = {
        talos_cluster = {
          hostonly_addresses = { "00" = "10.0.10.200" }
          cluster_issuer = {
            name            = "platform-cluster-issuer"
            role_name       = "cilium-hubble"
            vault_role_name = "cilium-hubble"
            policy_name     = "cilium-hubble-issuer"
            namespace       = "cert-manager"
            service_account = "cert-manager"
            auth_path       = "cilium-hubble"
            pki_mount_path  = "pki-intermediate"
            issue_path      = "pki-intermediate/sign/cilium-hubble"
          }
          mesh_cluster_issuer = {
            name            = "platform-mesh-issuer"
            namespace       = "cert-manager"
            service_account = "platform-mesh-issuer"
            auth_role_name  = "cilium-hubble-mesh"
            pki_role_name   = "cilium-hubble"
            pki_mount_path  = "pki-mesh"
            issue_path      = "sign"
            auth_path       = "cilium-hubble"
          }
          external_secrets = {
            kv_mount_path   = "secret"
            kv_paths        = ["example-owner/addons/hubble-ui"]
            role_name       = "cilium-hubble-es"
            policy_name     = "cilium-hubble-es"
            namespace       = "external-secrets"
            service_account = "external-secrets"
          }
        }
        hubble_tls_certificates = {
          "hubble-server-certs" = {
            namespace   = "kube-system"
            common_name = "*.cilium-hubble.hubble-grpc.cilium.io"
            dns_names   = ["*.cilium-hubble.hubble-grpc.cilium.io"]
            usages      = ["digital signature", "server auth", "client auth"]
          }
          "hubble-relay-client-certs" = {
            namespace   = "kube-system"
            common_name = "*.hubble-relay.cilium.io"
            dns_names   = ["*.hubble-relay.cilium.io"]
            usages      = ["digital signature", "client auth"]
          }
        }
      }
    }
  }

  assert {
    condition = (
      module.manifest_certificate["hubble-server-certs"].certificate.issuer_ref.name == "platform-mesh-issuer" &&
      module.manifest_certificate["hubble-relay-client-certs"].certificate.issuer_ref.name == "platform-mesh-issuer"
    )
    error_message = "Hubble mTLS certificates must be issued by platform-mesh-issuer to match ConfigMap/cilium-mesh-ca mounted by hubble-relay."
  }
}

run "service_selectors_pin_immutable_namespace" {
  command = plan

  assert {
    condition = (
      lookup(kubernetes_manifest.owner_lb_ip_pool["obs"].manifest.spec.serviceSelector.matchLabels, "io.kubernetes.service.namespace", "") == local.owner_l2_namespaces["obs"] &&
      lookup(kubernetes_manifest.owner_l2_announcement_policy["obs"].manifest.spec.serviceSelector.matchLabels, "io.kubernetes.service.namespace", "") == local.owner_l2_namespaces["obs"]
    )
    error_message = "Owner IP pool and L2 announcement policy must pin io.kubernetes.service.namespace to the owner's dedicated namespace."
  }

  assert {
    condition = (
      lookup(kubernetes_manifest.lb_ip_pool[0].manifest.spec.serviceSelector.matchLabels, "io.kubernetes.service.namespace", "") == "${local.foundation_owner_code}-l2-announcement" &&
      lookup(kubernetes_manifest.l2_announcement_policy.manifest.spec.serviceSelector.matchLabels, "io.kubernetes.service.namespace", "") == "${local.foundation_owner_code}-l2-announcement"
    )
    error_message = "Platform catalog IP pool and L2 announcement policy must pin io.kubernetes.service.namespace to the platform L2 namespace."
  }
}
