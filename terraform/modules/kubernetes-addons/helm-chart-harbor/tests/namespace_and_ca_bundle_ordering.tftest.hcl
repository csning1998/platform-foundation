mock_provider "helm" {}
mock_provider "kubernetes" {}

run "creates_namespace_before_ca_secret_and_matches_secret_resource_name" {
  command = plan

  variables {
    helm_config = {
      release_name     = "harbor"
      chart_repository = "https://helm.goharbor.io"
      version          = "1.19.0"
      namespace        = "harbor"
      create_namespace = true
      timeout          = 600
    }
    harbor_config = {
      hostname       = "harbor.example.invalid"
      notary_prefix  = "notary"
      admin_password = "test"
      secret_key     = "test"
      dns_sans       = ["harbor.example.invalid"]
    }
    expose_config = {
      type           = "nodePort"
      tls_enabled    = false
      node_port_http = 30002
    }
    ca_bundle = {
      name        = "harbor-ca-resource"
      content     = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
      secret_name = "harbor-ca-mismatched"
    }
  }

  assert {
    condition     = helm_release.harbor.create_namespace == false
    error_message = "helm_release.harbor must delegate namespace creation to kubernetes_namespace_v1.harbor to order ca_bundle Secret creation after the namespace."
  }

  assert {
    condition     = yamldecode(helm_release.harbor.values[0]).caBundleSecretName == "harbor-ca-resource"
    error_message = "caBundleSecretName must reference kubernetes_secret_v1.harbor_ca_bundle[0].metadata[0].name."
  }
}
