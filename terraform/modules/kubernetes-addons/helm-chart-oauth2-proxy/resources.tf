resource "helm_release" "proxy" {
  name             = var.helm_config.release_name
  repository       = var.helm_config.chart_repository
  chart            = "oauth2-proxy"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = var.helm_config.create_namespace
  timeout          = var.helm_config.timeout

  values = [
    yamlencode({
      replicaCount = var.proxy_config.replica_count
      config = {
        existingSecret = var.proxy_config.existing_secret_name
      }
      extraArgs = merge({
        provider        = var.proxy_config.provider_type
        oidc-issuer-url = var.proxy_config.oidc_issuer_url
        redirect-url    = var.proxy_config.redirect_url
        email-domain    = var.proxy_config.email_domains
        upstream        = var.proxy_config.upstreams
        cookie-secure   = tostring(var.proxy_config.cookie_secure)
      }, var.proxy_config.extra_args)
    })
  ]
}
