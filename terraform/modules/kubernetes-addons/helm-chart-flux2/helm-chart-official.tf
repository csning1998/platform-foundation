
locals {
  cluster_scoped_kinds = [
    "CustomResourceDefinition",
    "ClusterRole",
    "ClusterRoleBinding",
    "Namespace",
    "ValidatingAdmissionPolicy",
    "ValidatingAdmissionPolicyBinding",
    "MutatingWebhookConfiguration",
    "ValidatingWebhookConfiguration",
    "PriorityClass",
    "StorageClass",
    "IngressClass",
    "GatewayClass",
  ]

  flux2_raw_docs = [
    for part in(var.helm_config.mode == "template" ? split("\n---\n", trimprefix(replace(data.helm_template.flux2[0].manifest, "\r\n", "\n"), "---\n")) : []) :
    yamldecode(part)
    if trimspace(part) != "" && try(yamldecode(part), null) != null
  ]

  flux2_rendered_manifest = join("\n---\n", [
    for doc in local.flux2_raw_docs : (
      contains(local.cluster_scoped_kinds, try(doc.kind, "")) || try(doc.metadata.namespace, "") != ""
      ? trimspace(yamlencode(doc))
      : trimspace(yamlencode(merge(doc, { metadata = merge(doc.metadata, { namespace = var.helm_config.namespace }) })))
    )
  ])

  flux2_values = [yamlencode({
    installCRDs        = true
    clusterDomain      = var.flux_config.cluster_domain
    logLevel           = var.flux_config.log_level
    watchAllNamespaces = var.flux_config.watch_all_namespaces
    policies = {
      create = var.flux_config.network_policies
    }
    multitenancy = {
      enabled               = var.flux_config.multitenancy.enabled
      defaultServiceAccount = var.flux_config.multitenancy.default_service_account
      privileged            = var.flux_config.multitenancy.privileged
    }
    sourceController = {
      create = var.flux_config.controllers.source
    }
    kustomizeController = {
      create = var.flux_config.controllers.kustomize
    }
    helmController = {
      create = var.flux_config.controllers.helm
    }
    notificationController = {
      create = var.flux_config.controllers.notification
    }
    imageReflectionController = {
      create = var.flux_config.controllers.image_reflector
    }
    imageAutomationController = {
      create = var.flux_config.controllers.image_automation
    }
  })]

  flux2_controller_deployments = sort(compact([
    var.flux_config.controllers.source ? "source-controller" : "",
    var.flux_config.controllers.kustomize ? "kustomize-controller" : "",
    var.flux_config.controllers.helm ? "helm-controller" : "",
    var.flux_config.controllers.notification ? "notification-controller" : "",
    var.flux_config.controllers.image_reflector ? "image-reflector-controller" : "",
    var.flux_config.controllers.image_automation ? "image-automation-controller" : "",
  ]))
}

# Disables pre-install hook jobs because Talos applies inlineManifests before CNI and API readiness.
data "helm_template" "flux2" {
  count = var.helm_config.mode == "template" ? 1 : 0

  name             = "flux2"
  namespace        = var.helm_config.namespace
  chart            = "${var.helm_config.chart_repository}/flux2"
  version          = var.helm_config.version
  kube_version     = var.helm_config.kubernetes_version
  include_crds     = true
  disable_webhooks = true
  values           = local.flux2_values
}

resource "helm_release" "flux2" {
  count = var.helm_config.mode == "release" ? 1 : 0

  name             = "flux2"
  repository       = var.helm_config.chart_repository
  chart            = "flux2"
  version          = var.helm_config.version
  namespace        = var.helm_config.namespace
  create_namespace = true
  wait             = var.helm_config.wait
  timeout          = var.helm_config.timeout
  values           = local.flux2_values
}
