mock_provider "kubernetes" {}

variables {
  certificate_config = {
    name        = "example-tls"
    namespace   = "default"
    common_name = "example.internal"
    dns_names   = ["example.internal"]
  }
  issuer_ref = {
    name = "platform-cluster-issuer"
  }
}

run "defaults_private_key_size_to_ecdsa_256" {
  command = plan

  assert {
    condition     = kubernetes_manifest.certificate.manifest.spec.privateKey.algorithm == "ECDSA" && kubernetes_manifest.certificate.manifest.spec.privateKey.size == 256
    error_message = "Certificate privateKey must default to ECDSA 256 for backwards compatibility."
  }
}

run "supports_explicit_ecdsa_384_private_key_size" {
  command = plan

  variables {
    certificate_config = {
      name             = "example-p384-tls"
      namespace        = "example-ns"
      common_name      = "example-p384.internal"
      dns_names        = ["example-p384.internal"]
      private_key_size = 384
    }
  }

  assert {
    condition     = kubernetes_manifest.certificate.manifest.spec.privateKey.algorithm == "ECDSA" && kubernetes_manifest.certificate.manifest.spec.privateKey.size == 384
    error_message = "Certificate privateKey.size must honor private_key_size = 384 to satisfy EC P-384 Vault PKI roles."
  }
}
