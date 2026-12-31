mock_provider "kubernetes" {}

variables {
  vault_config = {
    address   = "https://192.0.2.10:443"
    auth_path = "example-auth"
    ca_cert   = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
  }
  issuer_config = {
    name            = "example-issuer"
    namespace       = "cert-manager"
    service_account = "example-issuer-sa"
    vault_role_name = "example-vault-role"
    pki_mount_path  = "pki-intermediate"
    issue_path      = "sign"
  }
}

run "cluster_issuer_output_depends_on_managed_manifest" {
  command = apply

  override_resource {
    target = kubernetes_manifest.cluster_issuer
    values = {
      object = {
        metadata = {
          name = "managed-issuer-name"
        }
      }
    }
  }

  assert {
    condition     = output.cluster_issuer.name == "managed-issuer-name"
    error_message = "output.cluster_issuer.name must reference kubernetes_manifest.cluster_issuer.object.metadata.name to make downstream Certificates wait for the ClusterIssuer resource."
  }
}

run "supports_distinct_pki_role_name_and_vault_auth_role_name" {
  command = plan

  variables {
    issuer_config = {
      name            = "platform-mesh-issuer"
      namespace       = "cert-manager"
      service_account = "platform-mesh-issuer"
      vault_role_name = "platform-foundation-cilium-hubble-mesh"
      pki_role_name   = "platform-foundation-cilium-hubble"
      pki_mount_path  = "pki-mesh"
      issue_path      = "sign"
    }
  }

  assert {
    condition     = kubernetes_manifest.cluster_issuer.manifest.spec.vault.path == "pki-mesh/sign/platform-foundation-cilium-hubble"
    error_message = "ClusterIssuer spec.vault.path must use pki_role_name when distinct from vault_role_name."
  }

  assert {
    condition     = kubernetes_manifest.cluster_issuer.manifest.spec.vault.auth.kubernetes.role == "platform-foundation-cilium-hubble-mesh"
    error_message = "ClusterIssuer auth.kubernetes.role must remain vault_role_name."
  }
}
