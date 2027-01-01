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
    condition     = output.hubble_tls.certificates["hubble-server-certs"].common_name == "*.example-owner-vault-frontend.hubble-grpc.cilium.io"
    error_message = "Hubble server certificate CN must use the cluster name instead of default."
  }

  assert {
    condition     = output.hubble_tls_domains == output.hubble_tls.domains && output.hubble_tls_certificates == output.hubble_tls.certificates
    error_message = "Deprecated Expand-Contract Hubble TLS outputs must mirror hubble_tls."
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

run "telemetry_disabled_by_default_and_operator_replicas_follow_node_count" {
  command = plan

  variables {
    cilium_config = {
      node_count = 1
      mtu        = 1450
    }
  }

  assert {
    condition     = output.telemetry_endpoints == null
    error_message = "telemetry_endpoints must be null when telemetry_config.enabled is false."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).operator.replicas == 1
    error_message = "operator.replicas must be 1 when node_count is 1."
  }

  assert {
    condition     = !contains(keys(yamldecode(data.helm_template.cilium[0].values[0])), "prometheus")
    error_message = "Disabled telemetry must not inject prometheus overrides into Helm values."
  }
}

run "renders_prometheus_telemetry_for_agent_operator_and_hubble" {
  command = plan

  variables {
    cilium_config = {
      node_count = 3
      mtu        = 1450
    }

    hubble_config = {
      enabled = true
    }

    telemetry_config = {
      enabled = true
    }
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).operator.replicas == 2
    error_message = "operator.replicas must cap at 2 when node_count is 3."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).prometheus.enabled == true
    error_message = "Enabled telemetry must turn on cilium-agent prometheus metrics."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).prometheus.port == 9962
    error_message = "Default cilium-agent prometheus port must be 9962."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).prometheus.metricsService == true && !contains(keys(yamldecode(data.helm_template.cilium[0].values[0]).prometheus), "metrics")
    error_message = "cilium-agent prometheus must use boolean metricsService instead of an object-typed metrics field."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).operator.prometheus.port == 9963 && yamldecode(data.helm_template.cilium[0].values[0]).operator.prometheus.metricsService == true
    error_message = "Default cilium-operator prometheus port must be 9963 with metricsService enabled."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).hubble.metrics.port == 9965
    error_message = "Default Hubble metrics port must be 9965."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).hubble.metrics.tls.enabled == false
    error_message = "Default Hubble metrics TLS must be disabled for plain HTTP scraping."
  }

  assert {
    condition     = output.telemetry_endpoints.metrics_path == "/metrics" && output.telemetry_endpoints.agent.port == 9962 && output.telemetry_endpoints.operator.port == 9963 && output.telemetry_endpoints.hubble.port == 9965
    error_message = "telemetry_endpoints output must expose agent, operator, and hubble scrape settings."
  }
}

run "rejects_duplicate_telemetry_ports" {
  command = plan

  variables {
    cilium_config = {
      node_count = 3
      mtu        = 1450
    }

    telemetry_config = {
      enabled       = true
      agent_port    = 9962
      operator_port = 9962
    }
  }

  expect_failures = [
    var.telemetry_config,
  ]
}

run "rejects_cluster_name_longer_than_32_characters" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 1
      mtu          = 1450
      cluster_name = "platform-foundation-cilium-hubble"
      cluster_id   = 1
    }
  }

  expect_failures = [
    var.cilium_config,
  ]
}

run "rejects_invalid_cluster_name_format" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 1
      mtu          = 1450
      cluster_name = "Invalid_Cluster-"
      cluster_id   = 1
    }
  }

  expect_failures = [
    var.cilium_config,
  ]
}

run "rejects_default_cluster_name_with_nonzero_cluster_id" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 1
      mtu          = 1450
      cluster_name = "default"
      cluster_id   = 1
    }
  }

  expect_failures = [
    var.cilium_config,
  ]
}

run "renders_clustermesh_ecdsa_p256_private_key" {
  command = plan

  variables {
    cilium_config = {
      node_count   = 1
      mtu          = 1450
      cluster_name = "cilium-hubble"
      cluster_id   = 1
    }

    clustermesh_config = {
      enabled       = true
      apiserver_vip = "172.16.129.252"
      issuer_name   = "platform-cluster-issuer"
      mesh_ca_pem   = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----\n"
    }
  }

  assert {
    condition     = lookup(yamldecode(data.helm_template.cilium[0].values[0]).clustermesh.apiserver.tls.auto, "privateKey", null) == { algorithm = "ECDSA", size = 256 }
    error_message = "ClusterMesh cert-manager auto TLS must configure privateKey = { algorithm = \"ECDSA\", size = 256 } to match Vault EC PKI roles."
  }

  assert {
    condition     = yamldecode(data.helm_template.cilium[0].values[0]).clustermesh.config.enabled == true
    error_message = "clustermesh.config.enabled must be true whenever clustermesh is enabled to render ConfigMap/clustermesh-remote-users for non-legacy authMode even with zero remote clusters."
  }
}

run "installs_cilium_via_helm_release_when_mode_is_release" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "1.20.2"
      kubernetes_version = "1.36.5"
      mode               = "release"
      wait               = true
      timeout            = 600
    }
    cilium_config = {
      node_count = 1
      mtu        = 1450
    }
  }

  assert {
    condition     = length(output.inline_manifests) == 0 && output.release.name == "cilium" && output.release.namespace == "kube-system"
    error_message = "helm-chart-cilium must install via helm_release and emit empty inline_manifests when mode is release."
  }
}
