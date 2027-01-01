output "cert_manager_release" {
  description = "Metadata of the cert-manager Helm release installed on the SPIRE Child cluster."
  value       = module.helm_chart_cert_manager.release
}

output "spire_crds_release" {
  description = "Metadata of the spire-crds Helm release installed on the SPIRE Child cluster."
  value = {
    name      = helm_release.spire_crds.name
    namespace = helm_release.spire_crds.namespace
    version   = helm_release.spire_crds.version
  }
}

output "required_crds_ready" {
  description = "Map of verified Established Cilium, cert-manager, and SPIRE CRDs required by provision-spire-child."
  value = {
    for name in sort(keys(data.kubernetes_resource.required_crds)) : name => true
  }
}
