
output "cilium_l2_announcement_service_vips" {
  description = "VIPs allocated via CiliumLoadBalancerIPPool for the catalog entries of this repository."
  value       = { for key, seg in local.fronted_segments : key => seg.service_vip_config.vip }
}

output "hubble_ui" {
  description = "Hubble UI access details including ingress hostname, Gateway VIP, and Vault credential path."
  value = {
    hostname    = module.manifest_cilium_hubble.hubble_ui.hostname
    gateway_vip = module.manifest_cilium_hubble.hubble_ui.gateway_vip
    login_user  = module.manifest_cilium_hubble.hubble_ui.login_user
    password_at = "${local.cilium_hubble_external_secrets.kv_mount_path}/${module.manifest_cilium_hubble.hubble_ui.kv_path}, field password"
  }
}

output "flux_pull_secret" {
  description = "Core v1 write-only Harbor pull Secret coordinates when Day-0 Flux OCI is enabled on platform-cilium-hubble, null otherwise."
  value = local.flux_auth_enabled ? {
    namespace            = local.flux_namespace
    auth_secret_name     = kubernetes_secret_v1.flux_harbor_auth[0].metadata[0].name
    auth_secret_revision = var.flux_config.secret_revision
  } : null
}
