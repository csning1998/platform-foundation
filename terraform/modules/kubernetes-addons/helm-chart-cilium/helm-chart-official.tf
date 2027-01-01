
locals {
  gateway_api_enabled = var.cilium_config.gateway_api != null

  # hubble_tls_domains lists the names included in Hubble server and relay gRPC mTLS certificates.
  hubble_tls_domains = ["hubble-grpc.cilium.io", "hubble-relay.cilium.io"]

  # Hubble uses caller-issued Secrets because the chart duplicates hubble.tls.auto.privateKey and drops ECDSA.
  hubble_tls_certificates = {
    "hubble-server-certs" = {
      common_name = "*.${var.cilium_config.cluster_name}.hubble-grpc.cilium.io"
      usages      = ["digital signature", "server auth", "client auth"]
    }
    "hubble-relay-client-certs" = {
      common_name = "*.hubble-relay.cilium.io"
      usages      = ["digital signature", "client auth"]
    }
  }

  clustermesh_ca_manifest = var.clustermesh_config.enabled ? yamlencode({
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = var.clustermesh_config.ca_bundle_configmap_name
      namespace = "kube-system"
    }
    data = {
      "ca.crt" = var.clustermesh_config.mesh_ca_pem
    }
  }) : null

  hubble = merge(
    { enabled = var.hubble_config.enabled },
    {
      for key, value in {
        relay = { enabled = true, tls = { client = { existingSecret = "hubble-relay-client-certs" } } }
        ui    = { enabled = true }
        tls = {
          auto   = { enabled = false }
          server = { existingSecret = "hubble-server-certs" }
        }
      } : key => value if var.hubble_config.enabled
    },
    var.hubble_config.enabled && var.telemetry_config.enabled ? {
      metrics = {
        enabled           = var.telemetry_config.hubble_enabled_metrics
        port              = var.telemetry_config.hubble_port
        enableOpenMetrics = var.telemetry_config.enable_open_metrics
        tls = {
          enabled = var.telemetry_config.hubble_metrics_tls
        }
        serviceMonitor = { enabled = false }
      }
    } : {}
  )

  telemetry_values = var.telemetry_config.enabled ? {
    prometheus = {
      enabled        = true
      port           = var.telemetry_config.agent_port
      metricsService = var.telemetry_config.metrics_service
    }
  } : {}

  operator_values = merge(
    { replicas = min(2, var.cilium_config.node_count) },
    var.telemetry_config.enabled ? {
      prometheus = {
        enabled        = true
        port           = var.telemetry_config.operator_port
        metricsService = var.telemetry_config.metrics_service
      }
    } : {}
  )
  # The agent omits SYS_MODULE because Talos blocks kernel module loading and mounts cgroupv2 and bpffs.
  cilium_values = [yamlencode(merge(
    local.telemetry_values,
    {
      kubeProxyReplacement = true
      ipam                 = { mode = "kubernetes" }
      l2announcements      = { enabled = true }
      # Talos applies inlineManifests only at initial bootstrap, not on subsequent node scaling.
      operator = local.operator_values
      hubble   = local.hubble

      cluster = {
        name = var.cilium_config.cluster_name
        id   = var.cilium_config.cluster_id
      }

      # Cilium operator requires Gateway API CRDs in the same inline manifest bundle read at startup.
      gatewayAPI = { enabled = local.gateway_api_enabled }

      MTU = var.cilium_config.mtu

      # Validated for in-cluster traffic only; external backends rely on HAProxy instead of Cilium SNAT.
      bpf = { masquerade = true }

      # k8sServiceHost targets node-local KubePrism to reach the API server before CNI initializes ClusterIP routing.
      k8sServiceHost = "localhost"
      k8sServicePort = var.cilium_config.kubeprism_port

      cgroup = {
        autoMount = { enabled = false }
        hostRoot  = "/sys/fs/cgroup"
      }

      securityContext = {
        capabilities = {
          ciliumAgent = [
            "CHOWN", "KILL", "NET_ADMIN", "NET_RAW", "IPC_LOCK", "SYS_ADMIN",
            "SYS_RESOURCE", "DAC_OVERRIDE", "FOWNER", "SETGID", "SETUID",
          ]
          cleanCiliumState = ["NET_ADMIN", "SYS_ADMIN", "SYS_RESOURCE"]
        }
      }
    },
    {
      for key, value in {
        tls = {
          caBundle = {
            enabled   = true
            name      = var.clustermesh_config.ca_bundle_configmap_name
            key       = "ca.crt"
            useSecret = false
          }
        }
        clustermesh = {
          useAPIServer         = true
          maxConnectedClusters = var.clustermesh_config.max_connected_clusters
          apiserver = {
            replicas = var.clustermesh_config.apiserver_replicas
            service = {
              type = "LoadBalancer"
              annotations = {
                "io.cilium/lb-ipam-ips" = var.clustermesh_config.apiserver_vip
              }
            }
            tls = {
              authMode = "cluster"
              auto = {
                enabled = true
                method  = "certmanager"
                privateKey = {
                  algorithm = "ECDSA"
                  size      = 256
                }
                certManagerIssuerRef = {
                  group = "cert-manager.io"
                  kind  = var.clustermesh_config.issuer_kind
                  name  = var.clustermesh_config.issuer_name
                }
              }
            }
          }
          config = {
            # Cilium 1.20.2 mounts clustermesh-remote-users when authMode != legacy; keep enabled even with zero peers.
            enabled = true
            domain  = "mesh.cilium.io"
            clusters = [
              for c in var.clustermesh_config.clusters : {
                name    = c.name
                address = c.address
                port    = c.port
                ips     = c.ips
              }
            ]
          }
        }
      } : key => value if var.clustermesh_config.enabled
    }
  ))]
}

# This data source renders Cilium as a manifest to feed Talos inlineManifests before the Kubernetes API server exists.
data "helm_template" "cilium" {
  count = var.helm_config.mode == "template" ? 1 : 0

  name         = "cilium"
  namespace    = "kube-system"
  chart        = "${var.helm_config.chart_repository}/cilium"
  version      = var.helm_config.version
  kube_version = var.helm_config.kubernetes_version
  values       = local.cilium_values
}

resource "helm_release" "cilium" {
  count = var.helm_config.mode == "release" ? 1 : 0

  name       = "cilium"
  repository = var.helm_config.chart_repository
  chart      = "cilium"
  version    = var.helm_config.version
  namespace  = "kube-system"
  wait       = var.helm_config.wait
  timeout    = var.helm_config.timeout
  values     = local.cilium_values
}

data "http" "gateway_api_crds" {
  count = local.gateway_api_enabled ? 1 : 0
  url   = "https://github.com/kubernetes-sigs/gateway-api/releases/download/${var.cilium_config.gateway_api.version}/standard-install.yaml"

  lifecycle {
    postcondition {
      condition     = sha256(self.response_body) == var.cilium_config.gateway_api.sha256
      error_message = "The Gateway API ${var.cilium_config.gateway_api.version} standard-install.yaml does not match the pinned digest."
    }
  }
}
