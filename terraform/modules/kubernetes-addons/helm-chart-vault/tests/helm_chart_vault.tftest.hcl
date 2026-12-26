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
