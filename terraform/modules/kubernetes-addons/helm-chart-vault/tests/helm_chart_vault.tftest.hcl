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

run "enables_rolling_update_and_reloader_annotation" {
  command = plan

  assert {
    condition     = yamldecode(helm_release.vault.values[0]).server.updateStrategyType == "RollingUpdate"
    error_message = "Helm values must set server.updateStrategyType to RollingUpdate."
  }

  assert {
    condition     = yamldecode(helm_release.vault.values[0]).server.statefulSet.annotations["secret.reloader.stakater.com/reload"] == "example-tls-secret"
    error_message = "Helm values must annotate the StatefulSet for Secret reload."
  }

  assert {
    condition     = yamldecode(helm_release.vault.values[0]).server.image.tag == "2.2.0"
    error_message = "Default image_tag must target 2.2.0."
  }
}

run "renders_transit_seal_login_script_from_template" {
  command = plan

  variables {
    transit_seal_config = {
      address     = "https://vault.example.invalid"
      ca_cert_pem = "-----BEGIN CERTIFICATE-----\nEXAMPLE\n-----END CERTIFICATE-----"
      auth_path   = "k8s-example"
      role_name   = "example-transit-role"
      audience    = "example-transit-aud"
      mount_path  = "transit"
      key_name    = "example-key"
    }
  }

  assert {
    condition     = yamldecode(helm_release.vault.values[0]).server.extraInitContainers[0].name == "transit-seal-login"
    error_message = "Transit seal config must attach the transit-seal-login init container."
  }

  assert {
    condition = yamldecode(helm_release.vault.values[0]).server.extraInitContainers[0].command[2] == join("\n", [
      "set -eu",
      "umask 077",
      "token=$(VAULT_ADDR='https://vault.example.invalid' VAULT_CACERT='/vault/transit-seal-ca/ca.crt' vault write -field=token 'auth/k8s-example/login' role='example-transit-role' jwt=@/vault/transit-seal-token/token)",
      "cat > /vault/transit-seal/seal.hcl <<EOF",
      "seal \"transit\" {",
      "  address         = \"https://vault.example.invalid\"",
      "  token           = \"$token\"",
      "  mount_path      = \"transit/\"",
      "  key_name        = \"example-key\"",
      "  tls_ca_cert     = \"/vault/transit-seal-ca/ca.crt\"",
      "  tls_server_name = \"vault.example.invalid\"",
      "}",
      "EOF",
    ])
    error_message = "Rendered transit-seal-login script must match the exact shell command and seal stanza."
  }
}

run "uses_deterministic_static_local_pv_when_configured" {
  command = plan

  variables {
    raft_config = {
      replicas = 1
    }
    vault_config = {
      tls_secret_name   = "example-tls-secret"
      storage_class     = "local-path"
      storage_size      = "5Gi"
      static_local_path = "/var/mnt/vault-raft"
    }
  }

  assert {
    condition     = output.raft_storage.mode == "static_local"
    error_message = "Setting static_local_path must switch Raft storage mode to static_local."
  }

  assert {
    condition     = output.raft_storage.storage_class == "vault-raft-local"
    error_message = "Static local Raft mode must bind pods to the vault-raft-local StorageClass."
  }

  assert {
    condition     = yamldecode(helm_release.vault.values[0]).server.dataStorage.storageClass == "vault-raft-local"
    error_message = "Helm values must configure server.dataStorage.storageClass to vault-raft-local."
  }

  assert {
    condition     = output.raft_storage.local_path == "/var/mnt/vault-raft"
    error_message = "Static local PV must point directly at the deterministic mount path instead of a random PVC UUID subdirectory."
  }

  assert {
    condition     = output.raft_storage.reclaim_policy == "Retain"
    error_message = "Static local PV must set reclaimPolicy to Retain."
  }

  assert {
    condition     = output.raft_storage.node_affinity_key == "kubernetes.io/os"
    error_message = "Static local PV node affinity must match kubernetes.io/os to survive Talos hostname regeneration on single-node OS-disk rebuild."
  }

  assert {
    condition     = output.raft_storage.pv_count == 1
    error_message = "Static local Raft mode must provision one PV for the single replica."
  }
}

run "configures_pvc_retention_policy_to_release_pv_on_delete" {
  command = plan

  variables {
    vault_config = {
      tls_secret_name   = "example-tls-secret"
      storage_class     = "local-path"
      storage_size      = "5Gi"
      static_local_path = "/var/mnt/vault-raft"
    }
  }

  assert {
    condition     = try(yamldecode(helm_release.vault.values[0]).server.persistentVolumeClaimRetentionPolicy.whenDeleted, null) == "Delete"
    error_message = "Helm values must set server.persistentVolumeClaimRetentionPolicy.whenDeleted to Delete to release bound static PVs during StatefulSet removal."
  }

  assert {
    condition     = try(yamldecode(helm_release.vault.values[0]).server.persistentVolumeClaimRetentionPolicy.whenScaled, null) == "Retain"
    error_message = "Helm values must set server.persistentVolumeClaimRetentionPolicy.whenScaled to Retain to protect Raft data during replica scale-down."
  }

  assert {
    condition     = try(yamldecode(helm_release.vault.values[0]).server.dataStorage.persistentVolumeClaimRetentionPolicy, null) == null
    error_message = "persistentVolumeClaimRetentionPolicy must reside under server in vault chart 0.34.1."
  }
}
