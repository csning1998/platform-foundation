# Dedicated Harbor OCI partitioning for Flux manifests, isolated per owner project and service.
locals {
  flux_excluded_local_services = toset([
    "spire/parent",
    "spire/child",
    "vault-downstream/frontend",
    "harbor-upstream/frontend",
    "haproxy/frontend",
  ])

  harbor_fqdn           = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn
  flux_local_owner_code = local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code

  flux_local_services = sort(flatten([
    for service, components in local.state.security_vault_downstream_tenants.vault_downstream_operators : [
      for component, _ in components : "${service}/${component}"
      if !contains(local.flux_excluded_local_services, "${service}/${component}")
    ]
  ]))

  flux_owner_services = merge(
    { (local.flux_local_owner_code) = local.flux_local_services },
    { for owner, data in local.state.security_vault_downstream_tenants.vault_downstream_owners : owner => sort(data.services) },
  )

  flux_projects = {
    for owner, services in local.flux_owner_services : owner => {
      project_name = "flux-${owner}"
      project_url  = "oci://${local.harbor_fqdn}/flux-${owner}"
      public       = true
      services = {
        for service in services : service => "oci://${local.harbor_fqdn}/flux-${owner}/${service}"
      }
    }
  }
}

ephemeral "random_password" "flux_pusher_secret" {
  for_each = local.flux_projects

  length      = 32
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "harbor_project" "flux_projects" {
  for_each = local.flux_projects

  name          = each.value.project_name
  public        = each.value.public
  force_destroy = true
}

# Scopes each pusher robot to a single owner Flux project to prevent cross-owner artifact overwrites.
resource "harbor_robot_account" "flux_pusher" {
  for_each = local.flux_projects

  name        = "flux-pusher"
  description = "Project-scoped robot account for pushing Flux OCI manifests to ${each.value.project_name}"
  level       = "project"

  secret_wo         = ephemeral.random_password.flux_pusher_secret[each.key].result
  secret_wo_version = local.robot_secret_version

  permissions {
    kind      = "project"
    namespace = harbor_project.flux_projects[each.key].name
    access {
      action   = "push"
      resource = "repository"
    }
    access {
      action   = "pull"
      resource = "repository"
    }
  }

  lifecycle {
    replace_triggered_by = [vault_kv_secret_v2.flux_pusher_creds[each.key]]
  }
}

# Keeps Flux pusher credentials inside the harbor-upstream operator Vault prefix without widening cross-owner ACLs.
resource "vault_kv_secret_v2" "flux_pusher_creds" {
  for_each = local.flux_projects
  provider = vault.downstream

  mount = "secret"
  name  = "${local.downstream_kv_paths["harbor-upstream"]["frontend"].robot}-flux-${each.key}"
  data_json_wo = jsonencode({
    username_pusher = format("robot$%s+flux-pusher", harbor_project.flux_projects[each.key].name)
    password_pusher = ephemeral.random_password.flux_pusher_secret[each.key].result
    project_name    = harbor_project.flux_projects[each.key].name
    project_url     = each.value.project_url
  })
  data_json_wo_version = local.robot_secret_version
}
