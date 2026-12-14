mock_provider "helm" {}
mock_provider "http" {}

variables {
  helm_config = {
    chart_repository   = "oci://registry.example.invalid/charts"
    version            = "1.20.2"
    kubernetes_version = "1.36.5"
  }
}

run "renders_clustermesh_ca_bundle_and_cluster_scoped_hubble_cn" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 3
      mtu          = 1450
      cluster_name = "example-owner-vault-frontend"
      cluster_id   = 130
    }

    hubble_config = {
      enabled = true
    }

    clustermesh_config = {
      enabled       = true
      apiserver_vip = "172.16.130.251"
      issuer_name   = "cilium-mesh-issuer"
      mesh_ca_pem   = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
      clusters = [
        {
          name    = "example-owner-hubble-frontend"
          address = "example-owner-hubble-frontend.mesh.cilium.io"
          port    = 2379
          ips     = ["172.16.129.251"]
        }
      ]
    }
  }

  assert {
    condition     = output.hubble_tls_certificates["hubble-server-certs"].common_name == "*.example-owner-vault-frontend.hubble-grpc.cilium.io"
    error_message = "Hubble server certificate CN must use the cluster name instead of default."
  }

  assert {
    condition     = contains(keys(output.inline_manifests), "cilium-mesh-ca")
    error_message = "inline_manifests must include cilium-mesh-ca when clustermesh is enabled."
  }

  assert {
    condition     = strcontains(output.inline_manifests["cilium-mesh-ca"], "ca.crt")
    error_message = "cilium-mesh-ca manifest must expose the ca.crt key."
  }
}

run "rejects_clustermesh_enabled_without_valid_cluster_id" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 3
      mtu          = 1450
      cluster_name = "example-owner-vault-frontend"
      cluster_id   = 0
    }

    clustermesh_config = {
      enabled       = true
      apiserver_vip = "172.16.130.251"
      issuer_name   = "cilium-mesh-issuer"
      mesh_ca_pem   = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
    }
  }

  expect_failures = [
    var.clustermesh_config,
  ]
}

run "rejects_private_key_in_clustermesh_ca_bundle" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 3
      mtu          = 1450
      cluster_name = "example-owner-vault-frontend"
      cluster_id   = 130
    }

    clustermesh_config = {
      enabled       = true
      apiserver_vip = "172.16.130.251"
      issuer_name   = "cilium-mesh-issuer"
      mesh_ca_pem   = "-----BEGIN PRIVATE KEY-----\nEXAMPLE\n-----END PRIVATE KEY-----\n"
    }
  }

  expect_failures = [
    var.clustermesh_config,
  ]
}
