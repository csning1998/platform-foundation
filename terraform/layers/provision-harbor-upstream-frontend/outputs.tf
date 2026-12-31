
output "harbor_upstream_registry_mirror" {
  description = "Coordinates for the Talos registry mirrors and the replicated Helm chart OCI repository."
  value = {
    host             = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn
    service_vip      = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.service_vip
    mirrors          = { for key, cache in local.proxy_caches : cache.upstream_domain => cache.project_name }
    chart_repository = "oci://${local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn}/${local.proxy_oci["helm_charts"].name}"
  }
}

output "harbor_upstream_flux_oci" {
  description = "Per-owner Harbor OCI Flux project coordinates and per-service artifact URLs."
  value = {
    for owner, project in local.flux_projects : owner => {
      project_name = harbor_project.flux_projects[owner].name
      project_url  = project.project_url
      public       = project.public
      pusher_robot = harbor_robot_account.flux_pusher[owner].full_name
      services     = project.services
    }
  }
}

output "harbor_upstream_projects" {
  description = "Declared Harbor projects partitioned by storage role."
  value = {
    proxy_caches = local.proxy_caches
    proxy_oci    = local.proxy_oci
  }
}

output "harbor_upstream_robot_accounts" {
  description = "Harbor robot account identities for automated delivery workflows."
  value = {
    helm_pusher = harbor_robot_account.helm_pusher.full_name
  }
}
