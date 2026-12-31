mock_provider "helm" {}
mock_provider "http" {}

run "rejects_whitespace_kubernetes_version_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "1.20.2"
      kubernetes_version = "   "
      mode               = "template"
    }
    cilium_config = {
      node_count = 1
      mtu        = 1450
    }
  }

  expect_failures = [var.helm_config]
}
