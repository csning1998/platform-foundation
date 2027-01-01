locals {
  keycloak_flux          = try(local.state.platform_keycloak_frontend_operators.flux, null)
  flux_bootstrap         = try(local.state.platform_keycloak_frontend_operators.flux_bootstrap, null)
  flux_namespace         = try(local.flux_bootstrap.namespace, try(local.keycloak_flux.namespace, "flux-system"))
  flux_auth_secret_name  = try(local.flux_bootstrap.auth_secret_name, null)
  flux_auth_enabled      = local.is_runtime_talos && local.flux_bootstrap != null && try(trimspace(local.flux_auth_secret_name), "") != ""
  flux_bootstrap_enabled = local.is_runtime_talos && local.flux_bootstrap != null
  flux_cluster_vars_hash = local.flux_bootstrap_enabled ? sha256(jsonencode(local.flux_bootstrap.cluster_vars)) : ""
}

resource "kubernetes_secret_v1" "flux_harbor_auth" {
  count      = local.flux_auth_enabled ? 1 : 0
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = local.flux_auth_secret_name
    namespace = local.flux_namespace
  }

  type = "kubernetes.io/dockerconfigjson"

  data_wo = {
    ".dockerconfigjson" = jsonencode({
      auths = {
        (local.keycloak_flux.host) = {
          username = ephemeral.vault_kv_secret_v2.harbor_upstream_robot[0].data["username_puller"]
          password = ephemeral.vault_kv_secret_v2.harbor_upstream_robot[0].data["password_puller"]
          auth     = base64encode("${ephemeral.vault_kv_secret_v2.harbor_upstream_robot[0].data["username_puller"]}:${ephemeral.vault_kv_secret_v2.harbor_upstream_robot[0].data["password_puller"]}")
        }
      }
    })
  }

  data_wo_revision = var.flux_config.secret_revision
}

resource "kubernetes_config_map_v1" "flux_cluster_vars" {
  count      = local.flux_bootstrap_enabled ? 1 : 0
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = local.flux_bootstrap.cluster_vars_name
    namespace = local.flux_bootstrap.namespace
  }

  data = local.flux_bootstrap.cluster_vars
}

resource "kubernetes_secret_v1" "flux_oci_ca" {
  count      = local.flux_bootstrap_enabled ? 1 : 0
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = local.flux_bootstrap.ca_secret_name
    namespace = local.flux_bootstrap.namespace
  }

  type = "Opaque"

  data = {
    "ca.crt" = local.flux_bootstrap.ca_cert_pem
  }
}

resource "kubernetes_manifest" "flux_oci_repository" {
  count = local.flux_bootstrap_enabled ? 1 : 0
  depends_on = [
    ephemeral.talos_cluster_health.this,
    kubernetes_secret_v1.flux_oci_ca,
  ]

  manifest = {
    apiVersion = "source.toolkit.fluxcd.io/v1"
    kind       = "OCIRepository"
    metadata = {
      name      = local.flux_bootstrap.repository_name
      namespace = local.flux_bootstrap.namespace
    }
    spec = {
      interval = local.flux_bootstrap.interval
      timeout  = "2m"
      provider = "generic"
      url      = local.flux_bootstrap.oci_url
      ref = {
        tag = local.flux_bootstrap.artifact_tag
      }
      insecure = false
      certSecretRef = {
        name = local.flux_bootstrap.ca_secret_name
      }
    }
  }
}

resource "kubernetes_manifest" "flux_helm_repository" {
  count = local.flux_bootstrap_enabled ? 1 : 0
  depends_on = [
    ephemeral.talos_cluster_health.this,
    kubernetes_secret_v1.flux_oci_ca,
    kubernetes_secret_v1.flux_harbor_auth,
  ]

  manifest = {
    apiVersion = "source.toolkit.fluxcd.io/v1"
    kind       = "HelmRepository"
    metadata = {
      name      = local.flux_bootstrap.helm_repository_name
      namespace = local.flux_bootstrap.namespace
    }
    spec = merge(
      {
        type     = "oci"
        interval = "10m"
        timeout  = "2m"
        provider = "generic"
        url      = local.flux_bootstrap.helm_repository_url
        insecure = false
        certSecretRef = {
          name = local.flux_bootstrap.ca_secret_name
        }
      },
      local.flux_auth_enabled ? {
        secretRef = {
          name = local.flux_bootstrap.auth_secret_name
        }
      } : {},
    )
  }
}

resource "kubernetes_manifest" "flux_kustomization" {
  for_each = local.flux_bootstrap_enabled ? local.flux_bootstrap.kustomizations : {}
  depends_on = [
    kubernetes_config_map_v1.flux_cluster_vars,
    kubernetes_manifest.flux_oci_repository,
    kubernetes_manifest.flux_helm_repository,
  ]

  manifest = {
    apiVersion = "kustomize.toolkit.fluxcd.io/v1"
    kind       = "Kustomization"
    metadata = {
      name      = each.key
      namespace = local.flux_bootstrap.namespace
      annotations = {
        "reconcile.fluxcd.io/requestedAt" = "cluster-vars-${local.flux_cluster_vars_hash}"
      }
    }
    spec = merge(
      {
        interval      = "5m"
        retryInterval = "1m"
        timeout       = "5m"
        path          = each.value.path
        prune         = each.value.prune
        force         = false
        wait          = true
        sourceRef = {
          kind = "OCIRepository"
          name = local.flux_bootstrap.repository_name
        }
        postBuild = {
          substituteFrom = [
            {
              kind     = "ConfigMap"
              name     = local.flux_bootstrap.cluster_vars_name
              optional = false
            }
          ]
        }
      },
      length(each.value.depends_on) > 0 ? {
        dependsOn = [for dep in each.value.depends_on : { name = dep }]
      } : {},
      length(each.value.common_labels) > 0 ? {
        commonMetadata = { labels = each.value.common_labels }
      } : {},
    )
  }
}
