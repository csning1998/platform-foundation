
resource "helm_release" "proxy" {
  name             = var.helm_config.release_name
  repository       = var.helm_config.chart_repository
  chart            = "oauth2-proxy"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = var.helm_config.create_namespace
  timeout          = var.helm_config.timeout

  values = [
    yamlencode(merge(
      {
        fullnameOverride = var.helm_config.release_name
        replicaCount     = var.proxy_config.replica_count
        config = {
          existingSecret = var.proxy_config.existing_secret_name
        }
        # extraArgs uses a slice because the chart renders map values with toString, turning lists into bracketed Go strings.
        extraArgs = concat(
          [
            "--provider=${var.proxy_config.provider_type}",
            "--oidc-issuer-url=${var.proxy_config.oidc_issuer_url}",
            "--redirect-url=${var.proxy_config.redirect_url}",
            "--cookie-secure=${tostring(var.proxy_config.cookie_secure)}",
          ],
          [for domain in var.proxy_config.email_domains : "--email-domain=${domain}"],
          [for upstream in var.proxy_config.upstreams : "--upstream=${upstream}"],
          var.proxy_config.provider_ca_config_map != null ? ["--provider-ca-file=${var.proxy_config.provider_ca_config_map.mount_path}/${var.proxy_config.provider_ca_config_map.key}"] : [],
          [for key, value in var.proxy_config.extra_args : "--${key}=${value}"],
        )
      },
      {
        for key, value in {
          extraVolumes = var.proxy_config.provider_ca_config_map != null ? [{
            name = "provider-ca"
            configMap = {
              name = var.proxy_config.provider_ca_config_map.name
            }
          }] : []
          extraVolumeMounts = var.proxy_config.provider_ca_config_map != null ? [{
            name      = "provider-ca"
            mountPath = var.proxy_config.provider_ca_config_map.mount_path
            readOnly  = true
          }] : []
        } : key => value if var.proxy_config.provider_ca_config_map != null
      }
    ))
  ]
}
