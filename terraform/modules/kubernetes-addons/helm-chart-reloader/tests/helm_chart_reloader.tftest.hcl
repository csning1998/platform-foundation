mock_provider "helm" {}

variables {
  helm_config = {
    chart_repository = "oci://registry.example.invalid/charts"
  }
}

run "renders_default_reloader_release" {
  command = plan

  assert {
    condition     = output.release.name == "reloader"
    error_message = "Release name must be reloader."
  }

  assert {
    condition     = output.release.version == "2.2.11"
    error_message = "Default chart version must be 2.2.11."
  }

  assert {
    condition     = yamldecode(helm_release.reloader[0].values[0]).reloader.watchGlobally == true
    error_message = "watchGlobally must default to true."
  }
}

run "omits_release_when_disabled" {
  command = plan

  variables {
    reloader_config = {
      enabled = false
    }
  }

  assert {
    condition     = output.release == null
    error_message = "Output release must be null when disabled."
  }
}
