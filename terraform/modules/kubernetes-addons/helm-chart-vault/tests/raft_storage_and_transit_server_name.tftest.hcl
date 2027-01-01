mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  helm_config = {
    chart_repository = "https://charts.example.invalid"
    version          = "0.34.1"
    namespace        = "example-ns"
  }
  raft_config = {
    replicas = 1
  }
  vault_config = {
    tls_secret_name = "example-tls-secret"
    storage_class   = "local-path"
  }
  service_config = {
    external_ip = "192.0.2.20"
  }
}

run "rejects_static_local_path_when_replicas_exceed_one" {
  command = plan

  variables {
    raft_config = {
      replicas = 3
    }
    vault_config = {
      tls_secret_name   = "example-tls-secret"
      storage_class     = "local-path"
      storage_size      = "5Gi"
      static_local_path = "/var/mnt/vault-raft"
    }
  }

  expect_failures = [var.vault_config]
}

run "retains_dynamic_pvcs_when_static_local_path_is_unset" {
  command = plan

  assert {
    condition     = try(yamldecode(helm_release.vault.values[0]).server.persistentVolumeClaimRetentionPolicy.whenDeleted, null) == "Retain"
    error_message = "Dynamic PVC mode must retain PVCs on StatefulSet deletion."
  }
}

run "strips_url_path_from_transit_tls_server_name_without_port" {
  command = plan

  variables {
    transit_seal_config = {
      address     = "https://vault.example.invalid/custom/prefix"
      ca_cert_pem = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----"
      auth_path   = "k8s-example"
      role_name   = "example-transit-role"
      audience    = "example-transit-aud"
      mount_path  = "transit"
      key_name    = "example-key"
    }
  }

  assert {
    condition     = strcontains(yamldecode(helm_release.vault.values[0]).server.extraInitContainers[0].command[2], "tls_server_name = \"vault.example.invalid\"")
    error_message = "tls_server_name must strip URL paths when address omits an explicit port."
  }
}
