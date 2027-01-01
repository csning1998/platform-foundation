locals {
  is_oci_chart = startswith(var.helm_config.chart_repository, "oci://")

  resolved_repository = local.is_oci_chart ? null : var.helm_config.chart_repository
  resolved_chart      = local.is_oci_chart ? "${var.helm_config.chart_repository}/harbor" : "harbor"
  resolved_external_url = coalesce(
    var.harbor_config.external_url,
    "${var.expose_config.tls_enabled ? "https" : "http"}://${var.harbor_config.hostname}"
  )

  harbor_metrics_annotations = {
    "prometheus.io/scrape" = "true"
    "prometheus.io/port"   = "8001"
    "prometheus.io/path"   = "/metrics"
  }

  expose_tls_values = merge(
    { enabled = var.expose_config.tls_enabled },
    {
      for k, v in {
        certSource = "secret"
        secret = {
          secretName = var.expose_config.tls_secret_name
        }
      } : k => v if var.expose_config.tls_enabled
    }
  )

  expose_ingress_values = {
    for k, v in {
      ingress = var.expose_config.type != "ingress" ? null : {
        hosts = {
          core   = var.harbor_config.hostname
          notary = "${var.harbor_config.notary_prefix}.${var.harbor_config.hostname}"
        }
        className = var.expose_config.ingress.class_name
        annotations = {
          "nginx.ingress.kubernetes.io/proxy-body-size" = "0"
          (var.expose_config.ingress.issuer_kind == "ClusterIssuer"
            ? "cert-manager.io/cluster-issuer"
            : "cert-manager.io/issuer"
          )                                           = var.expose_config.ingress.issuer_name
          "cert-manager.io/common-name"               = var.harbor_config.hostname
          "cert-manager.io/subject-alternative-names" = join(",", var.harbor_config.dns_sans)
          "cert-manager.io/duration"                  = var.expose_config.ingress.cert_duration
          "cert-manager.io/renew-before"              = var.expose_config.ingress.cert_renew_before
        }
      }
    } : k => v if v != null
  }

  expose_nodeport_values = {
    for k, v in {
      nodePort = var.expose_config.type == "nodePort" && var.expose_config.node_port_http != null ? {
        ports = {
          http = {
            nodePort = var.expose_config.node_port_http
          }
        }
      } : null
    } : k => v if v != null
  }

  persistence_values = merge(
    { enabled = var.external_services.s3 != null ? true : var.persistence_config.enabled },
    {
      for k, v in {
        imageChartStorage = var.external_services.s3 == null ? null : {
          type            = "s3"
          disableredirect = true
          s3 = {
            region         = var.external_services.s3.region
            bucket         = var.external_services.s3.bucket
            accesskey      = var.external_services.s3.access_key
            secretkey      = var.external_services.s3.secret_key
            regionendpoint = var.external_services.s3.endpoint
            forcePathStyle = true
            secure         = true
            v4auth         = true
            encrypt        = false
          }
        }
      } : k => v if v != null
    }
  )

  database_values = merge(
    { type = var.external_services.postgres != null ? "external" : "internal" },
    {
      for k, v in {
        external = var.external_services.postgres == null ? null : {
          host     = var.external_services.postgres.host
          port     = var.external_services.postgres.port
          username = "harbor"
          password = var.external_services.postgres.password
          sslmode  = "verify-ca"
        }
      } : k => v if v != null
    }
  )

  redis_values = merge(
    { type = var.external_services.redis != null ? "external" : "internal" },
    {
      for k, v in {
        external = var.external_services.redis == null ? null : {
          addr     = var.external_services.redis.host
          password = var.external_services.redis.password
          tlsOptions = {
            enable = true
          }
        }
      } : k => v if v != null
    }
  )

  ca_bundle_values = var.ca_bundle != null ? {
    caBundleSecretName = kubernetes_secret_v1.harbor_ca_bundle[0].metadata[0].name
  } : {}

  admin_password_values = var.harbor_config.existing_secret_admin_password != null && trimspace(var.harbor_config.existing_secret_admin_password) != "" ? {
    existingSecretAdminPassword = var.harbor_config.existing_secret_admin_password
    } : {
    harborAdminPassword = var.harbor_config.admin_password
  }

  secret_key_values = var.harbor_config.existing_secret_secret_key != null && trimspace(var.harbor_config.existing_secret_secret_key) != "" ? {
    existingSecretSecretKey = var.harbor_config.existing_secret_secret_key
    } : {
    secretKey = var.harbor_config.secret_key
  }

  credential_values = merge(local.admin_password_values, local.secret_key_values)
}

resource "helm_release" "harbor" {
  name             = var.helm_config.release_name
  repository       = local.resolved_repository
  chart            = local.resolved_chart
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  timeout          = var.helm_config.timeout
  create_namespace = false

  depends_on = [
    kubernetes_namespace_v1.harbor,
    kubernetes_secret_v1.harbor_ca_bundle
  ]

  values = [
    yamlencode(merge(
      local.credential_values,
      {
        externalURL = local.resolved_external_url
        trivy       = { enabled = var.harbor_config.enable_trivy }

        expose = merge(
          {
            type = var.expose_config.type
            tls  = local.expose_tls_values
          },
          local.expose_ingress_values,
          local.expose_nodeport_values
        )

        persistence = local.persistence_values
        database    = local.database_values
        redis       = local.redis_values

        metrics    = { enabled = true }
        core       = { podAnnotations = local.harbor_metrics_annotations }
        registry   = { podAnnotations = local.harbor_metrics_annotations }
        jobservice = { podAnnotations = local.harbor_metrics_annotations }
        exporter   = { podAnnotations = local.harbor_metrics_annotations }
      },
      local.ca_bundle_values
    )),
    yamlencode(var.helm_values_override)
  ]
}
