mock_provider "helm" {}
mock_provider "kubernetes" {}

run "standalone_https_repo_internal_services" {
  command = plan

  variables {
    helm_config = {
      release_name     = "harbor-upstream"
      chart_repository = "https://helm.goharbor.io"
      version          = "1.19.0"
      namespace        = "harbor"
      timeout          = 600
    }
    harbor_config = {
      hostname       = "harbor-upstream.example.invalid"
      external_url   = "http://192.0.2.10:30002"
      notary_prefix  = "notary"
      admin_password = "test"
      secret_key     = "test"
      dns_sans       = ["harbor-upstream.example.invalid"]
      enable_trivy   = false
    }
    expose_config = {
      type           = "nodePort"
      tls_enabled    = false
      node_port_http = 30002
    }
    persistence_config = {
      enabled = false
    }
  }

  assert {
    condition     = helm_release.harbor.name == "harbor-upstream"
    error_message = "Expected release name harbor-upstream."
  }

  assert {
    condition     = helm_release.harbor.repository == "https://helm.goharbor.io" && helm_release.harbor.chart == "harbor"
    error_message = "HTTPS repository mode must set repository and chart='harbor'."
  }

  assert {
    condition     = yamldecode(helm_release.harbor.values[0]).database.type == "internal" && yamldecode(helm_release.harbor.values[0]).redis.type == "internal"
    error_message = "Null external_services must render internal database and redis."
  }

  assert {
    condition     = yamldecode(helm_release.harbor.values[0]).persistence.enabled == false && yamldecode(helm_release.harbor.values[0]).expose.type == "nodePort"
    error_message = "Standalone PoC must disable persistence and expose nodePort."
  }

  assert {
    condition     = length(kubernetes_secret_v1.harbor_ca_bundle) == 0
    error_message = "Null ca_bundle must not create a CA bundle Secret."
  }
}

run "proxy_oci_repo_external_services_and_ingress" {
  command = plan

  variables {
    helm_config = {
      release_name     = "harbor"
      chart_repository = "oci://registry.example.invalid/helm-charts"
      version          = "1.19.0"
      namespace        = "harbor"
      timeout          = 600
    }
    harbor_config = {
      hostname       = "harbor.example.invalid"
      notary_prefix  = "notary"
      admin_password = "test"
      secret_key     = "test"
      dns_sans       = ["harbor.example.invalid", "notary.example.invalid"]
    }
    expose_config = {
      type            = "ingress"
      tls_enabled     = true
      tls_secret_name = "harbor-tls"
      ingress = {
        class_name        = "nginx"
        issuer_name       = "platform-issuer"
        issuer_kind       = "ClusterIssuer"
        cert_duration     = "720h"
        cert_renew_before = "240h"
      }
    }
    external_services = {
      postgres = {
        host     = "pg.example.invalid"
        port     = "5432"
        password = "test"
      }
      redis = {
        host     = "redis.example.invalid:6379"
        password = "test"
      }
      s3 = {
        bucket     = "harbor-bucket"
        region     = "us-east-1"
        access_key = "test"
        secret_key = "test"
        endpoint   = "https://minio.example.invalid"
      }
    }
    ca_bundle = {
      name        = "harbor-ca-bundle"
      content     = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
      secret_name = "harbor-ca-bundle"
    }
  }

  assert {
    condition     = helm_release.harbor.repository == null && helm_release.harbor.chart == "oci://registry.example.invalid/helm-charts/harbor"
    error_message = "OCI repository mode must omit repository and pass full oci:// chart path."
  }

  assert {
    condition     = yamldecode(helm_release.harbor.values[0]).database.type == "external" && yamldecode(helm_release.harbor.values[0]).redis.type == "external"
    error_message = "Configured external_services must render external database and redis."
  }

  assert {
    condition     = yamldecode(helm_release.harbor.values[0]).persistence.imageChartStorage.type == "s3" && yamldecode(helm_release.harbor.values[0]).expose.type == "ingress"
    error_message = "Configured s3 and ingress must render S3 storage and ingress exposure."
  }

  assert {
    condition     = length(kubernetes_secret_v1.harbor_ca_bundle) == 1
    error_message = "Configured ca_bundle must create one CA bundle Secret."
  }
}

run "uses_existing_secrets_without_inline_credentials_in_values" {
  command = plan

  variables {
    helm_config = {
      release_name     = "harbor-upstream"
      chart_repository = "https://helm.goharbor.io"
      version          = "1.19.0"
      namespace        = "harbor"
      timeout          = 600
    }
    harbor_config = {
      hostname                       = "harbor-upstream.example.invalid"
      notary_prefix                  = "notary"
      existing_secret_admin_password = "harbor-admin-secret"  # gitleaks:allow
      existing_secret_secret_key     = "harbor-secret-key"
      dns_sans                       = ["harbor-upstream.example.invalid"]
    }
    expose_config = {
      type           = "nodePort"
      tls_enabled    = false
      node_port_http = 30080
    }
  }

  assert {
    condition     = !contains(keys(yamldecode(helm_release.harbor.values[0])), "harborAdminPassword")
    error_message = "Helm values must omit harborAdminPassword when existing_secret_admin_password is set."
  }

  assert {
    condition     = !contains(keys(yamldecode(helm_release.harbor.values[0])), "secretKey")
    error_message = "Helm values must omit secretKey when existing_secret_secret_key is set."
  }

  assert {
    condition     = lookup(yamldecode(helm_release.harbor.values[0]), "existingSecretAdminPassword", null) == "harbor-admin-secret"
    error_message = "Helm values must pass existingSecretAdminPassword when configured."
  }

  assert {
    condition     = lookup(yamldecode(helm_release.harbor.values[0]), "existingSecretSecretKey", null) == "harbor-secret-key"
    error_message = "Helm values must pass existingSecretSecretKey when configured."
  }
}
