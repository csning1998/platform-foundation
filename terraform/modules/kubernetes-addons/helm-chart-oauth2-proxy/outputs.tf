
output "release" {
  description = "Structured metadata and target Service coordinates for the oauth2-proxy Helm release."
  value = {
    name         = helm_release.proxy.name
    namespace    = helm_release.proxy.namespace
    version      = helm_release.proxy.version
    service_name = helm_release.proxy.name
    service_port = 80
  }
}
