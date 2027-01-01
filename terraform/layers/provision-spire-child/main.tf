
# Pre-creates namespaces to apply privileged PSS for spire-system CSI/agent DaemonSets and restricted PSS for spire-server.
resource "kubernetes_namespace_v1" "spire_system" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name = local.spire_child_chart.system_namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "privileged"
      "pod-security.kubernetes.io/audit"   = "privileged"
      "pod-security.kubernetes.io/warn"    = "privileged"
    }
  }
}

resource "kubernetes_namespace_v1" "spire_server" {
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name = local.spire_child_chart.server_namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "restricted"
      "pod-security.kubernetes.io/audit"   = "restricted"
      "pod-security.kubernetes.io/warn"    = "restricted"
    }
  }
}

# Seeds the pki-intermediate-spire CA for the upstream agent's initial connection to SPIRE Parent.
resource "kubernetes_config_map_v1" "upstream_bundle" {
  metadata {
    name      = local.spire_child_chart.upstream_bundle_cm
    namespace = kubernetes_namespace_v1.spire_system.metadata[0].name
  }

  data = {
    (local.spire_child_chart.upstream_bundle_field) = local.state.platform_spire_parent.spire_upstream_authority_ca_cert_pem
  }
}

# This role issues the OIDC discovery listener certificate verified by the Child JWT backend.
resource "vault_pki_secret_backend_role" "oidc_discovery" {
  provider = vault.downstream

  backend = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.path
  name    = local.spire_child_cluster_name

  allowed_domains    = local.state.platform_spire_child.foundation_pki.map["spire-child"].dns_san
  allow_bare_domains = true
  allow_subdomains   = false
  allow_glob_domains = false
  allow_ip_sans      = true
  enforce_hostnames  = true
  require_cn         = true
  allow_any_name     = false

  key_type    = "ec"
  key_bits    = 256
  key_usage   = ["DigitalSignature"]
  server_flag = true
  client_flag = false

  max_ttl = 60 * 60 * 24 * 90 # 90 Days
  ttl     = 60 * 60 * 24 * 30 # 30 Days

  ou = local.state.platform_spire_child.foundation_pki.map["spire-child"].ou
}

# Dedicated Cilium IP pool and L2 announcement policy publish the child SPIRE OIDC discovery endpoint.
resource "kubernetes_manifest" "oidc_ip_pool" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata   = { name = "${local.spire_child_cluster_name}-oidc-discovery" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_oidc_service_labels }
      blocks          = [{ cidr = "${local.spire_child_oidc_vip}/32" }]
    }
  }
}

resource "kubernetes_manifest" "oidc_l2_announcement" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata   = { name = "${local.spire_child_cluster_name}-oidc-discovery" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_oidc_service_labels }
      loadBalancerIPs = true
    }
  }
}

locals {
  spire_child_oidc_service_labels = {
    "io.kubernetes.service.namespace" = local.spire_child_chart.server_namespace
    "io.kubernetes.service.name"      = local.spire_child_chart.oidc_service_name
  }

  spire_child_agent_service_labels = {
    "io.kubernetes.service.namespace" = local.spire_child_chart.server_namespace
    "io.kubernetes.service.name"      = local.spire_child_chart.internal_server_service
  }
}

# This pool exposes the child server on a static VIP for downstream VM and workstation agents.
resource "kubernetes_manifest" "agent_ip_pool" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata   = { name = "${local.spire_child_cluster_name}-agent-endpoint" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_agent_service_labels }
      blocks          = [{ cidr = "${local.spire_child_agent_vip}/32" }]
    }
  }
}

resource "kubernetes_manifest" "agent_l2_announcement" {
  depends_on = [ephemeral.talos_cluster_health.this]

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata   = { name = "${local.spire_child_cluster_name}-agent-endpoint" }
    spec = {
      serviceSelector = { matchLabels = local.spire_child_agent_service_labels }
      loadBalancerIPs = true
    }
  }
}

# This provisioner stores the SPIRE datastore on the Talos user volume to survive Helm release removal.
module "helm_chart_local_path_provisioner" {
  source     = "../../modules/kubernetes-addons/helm-chart-local-path-provisioner"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = "oci://ghcr.io/rancher/local-path-provisioner/charts"
    version          = var.chart_versions.local_path_provisioner
  }
  storage_config = {
    node_path      = local.state.platform_spire_child.talos_cluster.volume_mount_path
    reclaim_policy = "Retain"
  }
}

# Registers SPIRE Parent workload entries before chart deployment to prevent attestation failures.
resource "helm_release" "spire_nested" {
  depends_on = [
    module.spire_parent_registration,
    kubernetes_config_map_v1.upstream_bundle,
    module.manifest_certificate_oidc_discovery,
    kubernetes_manifest.oidc_ip_pool,
    kubernetes_manifest.oidc_l2_announcement,
    kubernetes_manifest.agent_ip_pool,
    kubernetes_manifest.agent_l2_announcement,
  ]

  name       = "spire"
  repository = "https://spiffe.github.io/helm-charts-hardened/"
  chart      = "spire-nested"
  version    = var.chart_versions.spire_nested
  namespace  = kubernetes_namespace_v1.spire_server.metadata[0].name
  wait       = true
  timeout    = 900

  values = [yamlencode(local.spire_nested_values)]

  # This precondition blocks deploy when the x509pop CA bundle is missing to prevent Child server startup failure.
  lifecycle {
    precondition {
      condition     = can(regex("^-----BEGIN CERTIFICATE-----", trimspace(local.state.security_vault_downstream_pki.spire_node_pki.ca_cert_pem)))
      error_message = "security-vault-downstream-pki MUST output the PEM CA certificate of the node attestation PKI."
    }
  }
}

locals {
  spire_nested_values = {
    tags = { nestedChildFull = true }

    global = {
      # Disables buggy upstream pre-delete hooks (swapped selectors, missing --cascade=foreground and --ignore-not-found in 0.30.2).
      deleteHooks = { enabled = false }
      spire = {
        clusterName = local.spire_child_cluster_name
        trustDomain = local.spiffe_trust_domain
        jwtIssuer   = local.spire_child_jwt_issuer
        caSubject = {
          country      = var.spire_child_ca_config.subject_country
          organization = local.spire_child_repository_name
          commonName   = local.spire_child_cluster_name
        }
        recommendations = { enabled = true }
        namespaces      = { create = false }
      }
    }

    # In-cluster external root server deployment is disabled in favor of upstream bare-metal/VM parent federation.
    "external-root-spire-server-full" = { enabled = false }

    "upstream-spire-agent" = {
      trustBundleFormat = "pem"
      extraEnvVars = [
        { name = "TZ", value = "UTC" },
      ]
      server = {
        address = local.spire_parent.node_ip
        port    = local.spire_parent.server_port
      }
    }

    "internal-spire-server" = {
      persistence = { type = "pvc", size = "1Gi", storageClass = module.helm_chart_local_path_provisioner.storage_class.name } # to preserve data after reboot
      extraEnv = [
        { name = "TZ", value = "UTC" },
      ]

      telemetry = {
        prometheus = {
          enabled = true
        }
      }

      podAnnotations = {
        "prometheus.io/scrape" = "true"
        "prometheus.io/port"   = "9988"
        "prometheus.io/path"   = "/metrics"
      }

      # This Service exposes the server on the static agent VIP for external VM and workstation agents.
      service = {
        type        = "LoadBalancer"
        port        = local.spire_child_agent_port
        annotations = { "lbipam.cilium.io/ips" = local.spire_child_agent_vip }
      }
      # nodeAttestor enables x509POP node attestation for VM agents bound to workloads via node aliases.
      nodeAttestor = {
        joinToken = { enabled = true }
        x509POP = {
          enabled  = true
          mode     = "externalPKI"
          caBundle = { bundle = local.state.security_vault_downstream_pki.spire_node_pki.ca_cert_pem }
        }
      }

      upstreamAuthority = {
        spire = {
          server = {
            address = local.spire_parent.node_ip
            port    = local.spire_parent.server_port
          }
        }
      }
    }

    "spiffe-oidc-discovery-provider" = {
      tls = {
        spire          = { enabled = false }
        externalSecret = { enabled = true, secretName = local.spire_child_chart.oidc_tls_secret }
      }
      service = {
        type        = "LoadBalancer"
        annotations = { "lbipam.cilium.io/ips" = local.spire_child_oidc_vip }
      }
    }
  }
}

resource "terraform_data" "addons_crds_ready" {
  lifecycle {
    precondition {
      condition = (
        length(try(local.state.platform_spire_child_addons.required_crds_ready, {})) > 0 &&
        alltrue(values(try(local.state.platform_spire_child_addons.required_crds_ready, {})))
      )
      error_message = "platform-spire-child-addons must be applied with all required_crds_ready true before applying provision-spire-child."
    }
  }
}

removed {
  from = helm_release.spire_crds

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.oidc_discovery_tls

  lifecycle {
    destroy = false
  }
}
