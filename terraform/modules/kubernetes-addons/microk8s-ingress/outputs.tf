
output "ingress" {
  description = "Installed ingress-nginx controller metadata."
  value = {
    namespace = helm_release.ingress_nginx.namespace
  }
}
