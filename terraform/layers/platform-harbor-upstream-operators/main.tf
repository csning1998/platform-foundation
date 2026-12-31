# Installs cert-manager with startupapicheck and wait_for_jobs to verify webhook TLS, CA injection, and discovery.
module "helm_chart_cert_manager" {
  source = "../../modules/kubernetes-addons/helm-chart-cert-manager"

  helm_config = {
    chart_repository = local.harbor_operator_chart_repository.cert_manager
    version          = var.operator_chart_versions.cert_manager
    namespace        = "cert-manager"
    mode             = "release"
    wait             = true
    timeout          = var.operator_chart_versions.timeout
  }
}

module "helm_chart_external_secrets" {
  source = "../../modules/kubernetes-addons/helm-chart-external-secrets"

  helm_config = {
    chart_repository = local.harbor_operator_chart_repository.external_secrets
    version          = var.operator_chart_versions.external_secrets
    namespace        = "external-secrets"
    mode             = "release"
    wait             = true
    timeout          = var.operator_chart_versions.timeout
  }
}

# Fails fast in Layer 2 if any operator CRD consumed by platform-harbor-upstream-addons is not Established.
data "kubernetes_resource" "required_crds" {
  for_each = local.required_operator_crds
  depends_on = [
    module.helm_chart_cert_manager,
    module.helm_chart_external_secrets,
  ]

  api_version = "apiextensions.k8s.io/v1"
  kind        = "CustomResourceDefinition"

  metadata {
    name = each.value
  }

  lifecycle {
    postcondition {
      condition     = anytrue([for c in coalesce(try(self.object.status.conditions, null), []) : c.type == "Established" && c.status == "True"])
      error_message = "CRD ${each.value} is not Established yet. Verify operator status before applying platform-harbor-upstream-addons."
    }
  }
}

# Fails fast if external-secrets cert-controller has not yet injected caBundle into validating webhooks.
data "kubernetes_resource" "external_secrets_webhooks" {
  for_each   = local.required_external_secrets_webhooks
  depends_on = [module.helm_chart_external_secrets]

  api_version = "admissionregistration.k8s.io/v1"
  kind        = "ValidatingWebhookConfiguration"

  metadata {
    name = each.value
  }

  lifecycle {
    postcondition {
      condition = (
        length(coalesce(try(self.object.webhooks, null), [])) > 0 &&
        alltrue([for w in coalesce(try(self.object.webhooks, null), []) : try(trimspace(w.clientConfig.caBundle), "") != ""])
      )
      error_message = "ValidatingWebhookConfiguration ${each.value} is missing an injected caBundle. Verify external-secrets-cert-controller before applying platform-harbor-upstream-addons."
    }
  }
}
