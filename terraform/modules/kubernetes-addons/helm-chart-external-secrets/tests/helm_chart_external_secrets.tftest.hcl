mock_provider "helm" {}

run "renders_minimal_crds_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "2.11.0"
      kubernetes_version = "v1.36.5"
      mode               = "template"
    }
  }

  assert {
    condition     = yamldecode(output.values).installCRDs == true && yamldecode(output.values).crds.createSecretStore == false
    error_message = "template mode must install CRDs and keep unused SecretStore CRDs disabled."
  }
}

run "installs_external_secrets_with_default_600s_timeout_in_release_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository = "oci://registry.example.invalid/charts"
      version          = "2.11.0"
      mode             = "release"
      wait             = true
    }
  }

  assert {
    condition     = helm_release.external_secrets[0].wait == true && helm_release.external_secrets[0].wait_for_jobs == true && helm_release.external_secrets[0].timeout == 600
    error_message = "release mode must wait for External Secrets workloads and hook jobs with a 600s default timeout for cold-start convergence."
  }
}

run "rejects_missing_kubernetes_version_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository = "oci://registry.example.invalid/charts"
      version          = "2.11.0"
      mode             = "template"
    }
  }

  expect_failures = [
    var.helm_config,
  ]
}

run "rejects_empty_kubernetes_version_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "2.11.0"
      kubernetes_version = ""
      mode               = "template"
    }
  }

  expect_failures = [
    var.helm_config,
  ]
}

run "rejects_whitespace_kubernetes_version_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "2.11.0"
      kubernetes_version = "   "
      mode               = "template"
    }
  }

  expect_failures = [
    var.helm_config,
  ]
}
