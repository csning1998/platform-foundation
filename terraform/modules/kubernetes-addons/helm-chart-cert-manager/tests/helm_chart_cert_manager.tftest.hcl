mock_provider "helm" {}

run "disables_startupapicheck_in_template_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/charts"
      version            = "v1.21.2"
      kubernetes_version = "v1.36.5"
      mode               = "template"
    }
  }

  assert {
    condition     = yamldecode(output.values).startupapicheck.enabled == false
    error_message = "template mode must disable startupapicheck because Talos inlineManifests do not execute Helm hooks."
  }
}

run "enables_startupapicheck_and_wait_for_jobs_in_release_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository = "oci://registry.example.invalid/charts"
      version          = "v1.21.2"
      mode             = "release"
      wait             = true
    }
  }

  assert {
    condition     = yamldecode(output.values).startupapicheck.enabled == true && helm_release.cert_manager[0].wait_for_jobs == true && helm_release.cert_manager[0].timeout == 600
    error_message = "release mode must enable startupapicheck, wait_for_jobs, and a 600s default timeout for cold-start convergence."
  }
}
