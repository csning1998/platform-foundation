
output "harbor_release" {
  description = "Metadata of the Harbor Helm release deployed on the Kubernetes runtime."
  value       = module.helm_chart_harbor.helm_release_metadata
}

output "harbor_vip_service" {
  description = "External VIP and endpoint coordinates served by the Harbor proxy Service."
  value = {
    vip  = local.harbor_endpoint.service_vip
    fqdn = local.harbor_endpoint.fqdn
  }
}
