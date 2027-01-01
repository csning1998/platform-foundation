
resource "harbor_registry" "proxy_registries" {
  for_each      = local.proxy_caches
  name          = each.value.registry_name
  endpoint_url  = each.value.endpoint_url
  provider_name = each.value.provider_name
}

# The proxy caches serve public upstream images. With anonymous pulls, the Talos machine configuration omits registry credentials.
resource "harbor_project" "proxy_projects" {
  for_each      = local.proxy_caches
  name          = each.value.project_name
  public        = true
  force_destroy = true
  registry_id   = harbor_registry.proxy_registries[each.key].registry_id
}

resource "harbor_project" "proxy_oci" {
  for_each      = local.proxy_oci
  name          = each.value.name
  public        = each.value.public
  force_destroy = true
}

resource "harbor_robot_account" "helm_puller" {
  name        = "helm-puller"
  description = "System level Robot account for Helm Provider to pull from local and proxy caches"
  level       = "system"

  secret_wo         = ephemeral.random_password.robot_secret["helm_puller"].result
  secret_wo_version = local.robot_secret_version

  permissions {
    kind      = "project"
    namespace = harbor_project.proxy_oci["helm_charts"].name
    access {
      action   = "pull"
      resource = "repository"
    }
  }

  dynamic "permissions" {
    for_each = harbor_project.proxy_projects
    content {
      kind      = "project"
      namespace = permissions.value.name
      access {
        action   = "pull"
        resource = "repository"
      }
    }
  }

  # Replacing the Vault secret triggers recreation of the robot account to prevent authentication drift.
  lifecycle {
    replace_triggered_by = [vault_kv_secret_v2.robot_helm_creds]
  }
}

resource "harbor_robot_account" "helm_pusher" {
  name        = "helm-pusher"
  description = "Robot account for pushing Helm charts to OCI registry"
  level       = "project"

  secret_wo         = ephemeral.random_password.robot_secret["helm_pusher"].result
  secret_wo_version = local.robot_secret_version
  permissions {
    kind      = "project"
    namespace = harbor_project.proxy_oci["helm_charts"].name
    access {
      action   = "push"
      resource = "repository"
    }
    access {
      action   = "pull"
      resource = "repository"
    }
  }

  # Replacing the Vault secret triggers recreation of the robot account to prevent authentication drift.
  lifecycle {
    replace_triggered_by = [vault_kv_secret_v2.robot_helm_creds]
  }
}

# Untracked write-only credentials require a unified secret resource to maintain rotation parity between Harbor and Vault.
resource "vault_kv_secret_v2" "robot_helm_creds" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["harbor-upstream"]["frontend"].robot
  data_json_wo = jsonencode({
    username_puller = "robot$helm-puller"
    password_puller = ephemeral.random_password.robot_secret["helm_puller"].result
    username_pusher = format("robot$%s+helm-pusher", harbor_project.proxy_oci["helm_charts"].name)
    password_pusher = ephemeral.random_password.robot_secret["helm_pusher"].result
  })
  data_json_wo_version = local.robot_secret_version
}

resource "vault_kv_secret_v2" "registry_harbor_mirror" {
  provider   = vault.downstream
  depends_on = [harbor_project.proxy_projects, harbor_project.proxy_oci, harbor_project.flux_projects]

  mount = local.state.security_vault_downstream_tenants.vault_downstream_tenants.registry_mount
  name  = "platform/harbor-upstream/registry-mirror"
  data_json = jsonencode({
    host             = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn
    service_vip      = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.service_vip
    metrics_port     = 9090
    node_ips         = local.harbor_node_ips
    mirrors          = { for key, cache in local.proxy_caches : cache.upstream_domain => cache.project_name }
    chart_repository = "oci://${local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn}/${local.proxy_oci["helm_charts"].name}"
    flux_projects    = local.flux_projects
  })
}
