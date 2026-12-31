mock_provider "helm" {
  mock_data "helm_template" {
    defaults = {
      manifest = "apiVersion: apps/v1\nkind: Deployment\nmetadata:\n  name: source-controller\n---\napiVersion: rbac.authorization.k8s.io/v1\nkind: ClusterRoleBinding\nmetadata:\n  name: crd-controller\n"
    }
  }
}

variables {
  helm_config = {
    chart_repository   = "oci://registry.example.invalid/helm-charts"
    version            = "2.20.0"
    kubernetes_version = "v1.36.5"
  }
}

run "renders_template_mode_with_core_controllers_only" {
  command = plan

  assert {
    condition     = contains(keys(output.inline_manifests), "flux2")
    error_message = "template mode must emit the flux2 entry in inline_manifests."
  }

  assert {
    condition     = startswith(output.inline_manifests["flux2"], "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: flux-system\n")
    error_message = "template mode must prepend the flux-system Namespace manifest."
  }

  assert {
    condition = anytrue([
      for doc in [for part in split("\n---\n", output.inline_manifests["flux2"]) : yamldecode(part) if trimspace(part) != ""] :
      doc.kind == "Deployment" && doc.metadata.name == "source-controller" && try(doc.metadata.namespace, "") == "flux-system"
    ])
    error_message = "template mode must inject metadata.namespace on namespace-scoped Flux2 resources omitted by helm_template."
  }

  assert {
    condition = alltrue([
      for doc in [for part in split("\n---\n", output.inline_manifests["flux2"]) : yamldecode(part) if trimspace(part) != ""] :
      try(doc.metadata.namespace, null) == null if doc.kind == "ClusterRoleBinding"
    ])
    error_message = "template mode must not inject metadata.namespace onto cluster-scoped resources such as ClusterRoleBinding."
  }

  assert {
    condition     = output.release == null
    error_message = "template mode must set output.release to null."
  }

  assert {
    condition     = yamldecode(output.values).installCRDs == true
    error_message = "Flux2 chart values must install CRDs."
  }

  assert {
    condition     = yamldecode(output.values).sourceController.create == true && yamldecode(output.values).kustomizeController.create == true && yamldecode(output.values).helmController.create == true
    error_message = "Core Flux controllers (source, kustomize, helm) must be enabled by default."
  }

  assert {
    condition     = yamldecode(output.values).notificationController.create == false && yamldecode(output.values).imageReflectionController.create == false && yamldecode(output.values).imageAutomationController.create == false
    error_message = "Optional Flux controllers must default to disabled."
  }

  assert {
    condition     = data.helm_template.flux2[0].disable_webhooks == true && data.helm_template.flux2[0].include_crds == true
    error_message = "template mode must disable pre-install hook jobs and include CRDs."
  }

  assert {
    condition     = output.controller_config.namespace == "flux-system" && output.controller_config.enabled_controllers == tolist(["helm-controller", "kustomize-controller", "source-controller"])
    error_message = "controller_config must expose flux-system and the sorted core controller Deployment names."
  }
}

run "installs_release_mode_when_selected" {
  command = plan

  variables {
    helm_config = {
      chart_repository = "oci://registry.example.invalid/helm-charts"
      version          = "2.20.0"
      mode             = "release"
      namespace        = "flux-system"
    }
  }

  assert {
    condition     = length(output.inline_manifests) == 0
    error_message = "release mode must emit an empty inline_manifests map."
  }

  assert {
    condition     = output.release.name == "flux2" && output.release.namespace == "flux-system" && output.release.version == "2.20.0"
    error_message = "release mode must emit structured release metadata."
  }

  assert {
    condition     = helm_release.flux2[0].create_namespace == true && helm_release.flux2[0].wait == true
    error_message = "release mode must create the namespace and wait for readiness."
  }
}

run "enables_optional_controllers_and_multitenancy" {
  command = plan

  variables {
    flux_config = {
      log_level = "debug"
      multitenancy = {
        enabled                 = true
        default_service_account = "tenant-reconciler"
        privileged              = false
      }
      controllers = {
        notification     = true
        image_reflector  = true
        image_automation = true
      }
    }
  }

  assert {
    condition     = yamldecode(output.values).logLevel == "debug" && yamldecode(output.values).multitenancy.enabled == true && yamldecode(output.values).multitenancy.privileged == false
    error_message = "flux_config must propagate log_level and multitenancy settings into rendered values."
  }

  assert {
    condition     = output.controller_config.enabled_controllers == tolist(["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller"])
    error_message = "controller_config must list all six enabled controllers in sorted order."
  }
}

run "rejects_invalid_mode" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/helm-charts"
      version            = "2.20.0"
      kubernetes_version = "v1.36.5"
      mode               = "invalid"
    }
  }

  expect_failures = [var.helm_config]
}

run "rejects_template_mode_without_kubernetes_version" {
  command = plan

  variables {
    helm_config = {
      chart_repository = "oci://registry.example.invalid/helm-charts"
      version          = "2.20.0"
      mode             = "template"
    }
  }

  expect_failures = [var.helm_config]
}

run "rejects_invalid_log_level" {
  command = plan

  variables {
    flux_config = {
      log_level = "trace"
    }
  }

  expect_failures = [var.flux_config]
}

run "omits_extra_objects_from_flux2_chart_values" {
  command = plan

  assert {
    condition     = !contains(keys(yamldecode(output.values)), "extraObjects")
    error_message = "flux2 chart values must omit extraObjects so Flux CRs reconcile in a downstream layer after CRDs are Established."
  }
}

run "rejects_flux2_chart_below_pq_tls_floor" {
  command = plan

  variables {
    helm_config = {
      chart_repository   = "oci://registry.example.invalid/helm-charts"
      version            = "2.19.0"
      kubernetes_version = "v1.36.5"
    }
  }

  expect_failures = [var.helm_config]
}
