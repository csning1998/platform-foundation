
locals {
  release_name = "vault"
  tls_dir      = "/vault/userconfig/${var.vault_config.tls_secret_name}"

  # Listener SANs stay under the cluster domain because pki-platform rejects bare names and loopback addresses.
  service_domain = "${var.helm_config.namespace}.svc.${var.raft_config.cluster_domain}"
  peer_names     = [for ordinal in range(var.raft_config.replicas) : "${local.release_name}-${ordinal}.${local.release_name}-internal.${local.service_domain}"]

  retry_join = join("\n", [
    for name in local.peer_names : <<-EOT
      retry_join {
        leader_api_addr       = "https://${name}:8200"
        leader_ca_cert_file   = "${local.tls_dir}/ca.crt"
        leader_tls_servername = "${name}"
      }
    EOT
  ])

  raft_config = <<-EOT
    ui = true

    listener "tcp" {
      address         = "[::]:8200"
      cluster_address = "[::]:8201"
      tls_cert_file   = "${local.tls_dir}/tls.crt"
      tls_key_file    = "${local.tls_dir}/tls.key"
    }

    storage "raft" {
      path = "/vault/data"
    ${local.retry_join}
    }

    service_registration "kubernetes" {}
  EOT

  static_local_enabled    = var.vault_config.static_local_path != null && trimspace(var.vault_config.static_local_path) != ""
  static_local_class_name = "vault-raft-local"
  static_local_pv_keys    = local.static_local_enabled ? toset([for ordinal in range(var.raft_config.replicas) : tostring(ordinal)]) : toset([])
  static_local_affinity   = "kubernetes.io/os"
  effective_storage_class = local.static_local_enabled ? local.static_local_class_name : var.vault_config.storage_class
}

resource "kubernetes_storage_class_v1" "raft_local" {
  count = local.static_local_enabled ? 1 : 0

  metadata {
    name = local.static_local_class_name
  }

  storage_provisioner = "kubernetes.io/no-provisioner"
  volume_binding_mode = "WaitForFirstConsumer"
  reclaim_policy      = "Retain"
}

resource "kubernetes_persistent_volume_v1" "raft_local" {
  for_each = local.static_local_pv_keys

  metadata {
    name = "${local.static_local_class_name}-${each.key}"
  }

  spec {
    capacity = {
      storage = var.vault_config.storage_size
    }
    access_modes                     = ["ReadWriteOnce"]
    persistent_volume_reclaim_policy = "Retain"
    storage_class_name               = kubernetes_storage_class_v1.raft_local[0].metadata[0].name

    persistent_volume_source {
      local {
        path = var.vault_config.static_local_path
      }
    }

    node_affinity {
      required {
        node_selector_term {
          match_expressions {
            key      = local.static_local_affinity
            operator = "In"
            values   = ["linux"]
          }
        }
      }
    }
  }
}

locals {
  transit_enabled = var.transit_seal_config != null
  transit_paths = {
    seal_dir   = "/vault/transit-seal"
    ca_dir     = "/vault/transit-seal-ca"
    token_dir  = "/vault/transit-seal-token"
    seal_file  = "/vault/transit-seal/seal.hcl"
    ca_file    = "/vault/transit-seal-ca/ca.crt"
    token_file = "/vault/transit-seal-token/token"
  }

  # This script sets umask 077 without echoing to keep the generated seal token readable by the Vault user alone.
  transit_login_script = local.transit_enabled ? chomp(templatefile("${path.module}/templates/transit-seal-login.sh.tftpl", {
    address     = var.transit_seal_config.address
    server_name = split(":", split("/", trimprefix(trimprefix(var.transit_seal_config.address, "https://"), "http://"))[0])[0]
    ca_file     = local.transit_paths.ca_file
    auth_path   = var.transit_seal_config.auth_path
    role_name   = var.transit_seal_config.role_name
    token_file  = local.transit_paths.token_file
    seal_file   = local.transit_paths.seal_file
    mount_path  = var.transit_seal_config.mount_path
    key_name    = var.transit_seal_config.key_name
  })) : ""

  # The filtered merge emits transit seal values only when transit auto-unseal is enabled.
  transit_values = merge([for enabled in [local.transit_enabled] : {
    extraArgs = "-config=${local.transit_paths.seal_file}"
    volumes = [
      { name = "transit-seal", emptyDir = { medium = "Memory" } },
      { name = "transit-seal-ca", configMap = { name = kubernetes_config_map_v1.transit_seal_ca[0].metadata[0].name } },
      {
        name = "transit-seal-token"
        projected = {
          sources = [{
            serviceAccountToken = {
              path              = "token"
              audience          = var.transit_seal_config.audience
              expirationSeconds = 600
            }
          }]
        }
      },
    ]
    volumeMounts = [
      { name = "transit-seal", mountPath = local.transit_paths.seal_dir, readOnly = true },
      { name = "transit-seal-ca", mountPath = local.transit_paths.ca_dir, readOnly = true },
    ]
    extraInitContainers = [{
      name    = "transit-seal-login"
      image   = "hashicorp/vault:${var.vault_config.image_tag}"
      command = ["/bin/sh", "-c", local.transit_login_script]
      volumeMounts = [
        { name = "transit-seal", mountPath = local.transit_paths.seal_dir },
        { name = "transit-seal-ca", mountPath = local.transit_paths.ca_dir, readOnly = true },
        { name = "transit-seal-token", mountPath = local.transit_paths.token_dir, readOnly = true },
      ]
      securityContext = {
        allowPrivilegeEscalation = false
        capabilities             = { drop = ["ALL"] }
      }
    }]
  } if enabled]...)
}

# Public upstream CA used by the init container and transit seal to verify the upstream Vault listener.
resource "kubernetes_config_map_v1" "transit_seal_ca" {
  count = local.transit_enabled ? 1 : 0

  metadata {
    name      = "${local.release_name}-transit-seal-ca"
    namespace = var.helm_config.namespace
  }

  data = {
    "ca.crt" = var.transit_seal_config.ca_cert_pem
  }
}

# This Helm release stores no secrets because cert-manager supplies TLS keys and pods mount transit tokens in memory.
resource "helm_release" "vault" {
  name       = local.release_name
  repository = var.helm_config.chart_repository
  chart      = "vault"
  version    = var.helm_config.version
  namespace  = var.helm_config.namespace
  timeout    = var.helm_config.timeout

  depends_on = [
    kubernetes_storage_class_v1.raft_local,
    kubernetes_persistent_volume_v1.raft_local,
  ]

  # Helm wait stays disabled because sealed pods report unready until transit seal or operator unseal completes.
  wait = false

  values = [yamlencode({
    global   = { tlsDisable = false }
    injector = { enabled = false }
    server = merge({
      image              = { repository = "hashicorp/vault", tag = var.vault_config.image_tag }
      updateStrategyType = "RollingUpdate"
      statefulSet = {
        annotations = {
          "secret.reloader.stakater.com/reload" = var.vault_config.tls_secret_name
        }
      }
      persistentVolumeClaimRetentionPolicy = {
        whenDeleted = local.static_local_enabled ? "Delete" : "Retain"
        whenScaled  = "Retain"
      }
      serviceAccount = { create = true, name = var.vault_config.service_account }
      # In-pod Vault CLI verifies loopback requests against the Service DNS name on the listener certificate.
      extraEnvironmentVars = {
        VAULT_CACERT          = "${local.tls_dir}/ca.crt"
        VAULT_TLS_SERVER_NAME = "${local.release_name}.${local.service_domain}"
      }
      extraVolumes = [{ type = "secret", name = var.vault_config.tls_secret_name }]
      dataStorage = {
        enabled      = true
        size         = var.vault_config.storage_size
        storageClass = local.effective_storage_class
      }
      ha = {
        enabled  = true
        replicas = var.raft_config.replicas
        raft = {
          enabled   = true
          setNodeId = true
          config    = local.raft_config
        }
      }
    }, local.transit_values)
  })]
}

# This Service exposes externalIPs for the active Vault pod because the upstream chart Service omits externalIPs.
resource "kubernetes_service_v1" "external" {
  depends_on = [helm_release.vault]

  metadata {
    name      = "${local.release_name}-external"
    namespace = var.helm_config.namespace
  }

  spec {
    type         = "ClusterIP"
    external_ips = [var.service_config.external_ip]

    selector = {
      "app.kubernetes.io/name" = local.release_name
      "component"              = "server"
      "vault-active"           = "true"
    }

    port {
      name        = "https"
      port        = var.service_config.port
      target_port = 8200
      protocol    = "TCP"
    }
  }
}
