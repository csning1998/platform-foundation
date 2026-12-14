
locals {
  gateway_api_enabled = var.cilium_config.gateway_api != null

  # The mTLS certificates of the Hubble server and relay gRPC endpoints contain these names.
  hubble_tls_domains = ["hubble-grpc.cilium.io", "hubble-relay.cilium.io"]

  # The chart renders a second privateKey key after hubble.tls.auto.privateKey, which drops the ECDSA algorithm.
  # The caller therefore issues the Secrets which the chart mounts. The server name includes the cluster.name default.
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
    }
  )
}

# The chart renders to a manifest, since Talos applies the CNI as an inline manifest before the API server exists.
data "helm_template" "cilium" {
  name         = "cilium"
  namespace    = "kube-system"
  chart        = "${var.helm_config.chart_repository}/cilium"
  version      = var.helm_config.version
  kube_version = var.helm_config.kubernetes_version

  # Talos denies the SYS_MODULE capability to workloads. The host provisions cgroupv2 and bpffs mounts.
  values = [yamlencode(merge(
    {
      kubeProxyReplacement = true
      ipam                 = { mode = "kubernetes" }
      l2announcements      = { enabled = true }
      operator             = { replicas = min(2, var.cilium_config.node_count) }
      hubble               = local.hubble

      cluster = {
        name = var.cilium_config.cluster_name
        id   = var.cilium_config.cluster_id
      }

      # The Gateway API CRDs are delivered as an inline manifest of the same machine configuration, and the Cilium operator reads the CRDs at start.
      gatewayAPI = { enabled = local.gateway_api_enabled }

      MTU = var.cilium_config.mtu

      # Retained as the configuration validated for in-cluster traffic. The setting does not resolve SNAT toward external backends, which HAProxy serves instead.
      bpf = { masquerade = true }

      # Route API server connections to node-local KubePrism endpoints. Disabling kube-proxy
      # prevents ClusterIP routing prior to CNI initialization.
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
                certManagerIssuerRef = {
                  group = "cert-manager.io"
                  kind  = var.clustermesh_config.issuer_kind
                  name  = var.clustermesh_config.issuer_name
                }
              }
            }
          }
          config = {
            enabled = length(var.clustermesh_config.clusters) > 0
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
