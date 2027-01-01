module "helm_chart_cert_manager" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/helm-chart-cert-manager"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.harbor_registry_mirror.chart_repository
    version          = var.operator_chart_versions.cert_manager
    namespace        = local.state.platform_keycloak_frontend.talos_cluster.cluster_issuer.namespace
    mode             = "release"
    wait             = true
    timeout          = var.operator_chart_versions.timeout
  }
}

module "helm_chart_external_secrets" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/helm-chart-external-secrets"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.harbor_registry_mirror.chart_repository
    version          = var.operator_chart_versions.external_secrets
    namespace        = local.state.platform_keycloak_frontend.talos_cluster.external_secrets.namespace
    mode             = "release"
    wait             = true
    timeout          = var.operator_chart_versions.timeout
  }
}

module "helm_chart_flux2" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/helm-chart-flux2"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.harbor_registry_mirror.chart_repository
    version          = var.operator_chart_versions.flux2
    namespace        = "flux-system"
    mode             = "release"
    wait             = true
    timeout          = var.operator_chart_versions.timeout
  }
}

data "kubernetes_resource" "required_crds" {
  for_each = local.is_runtime_talos ? local.required_operator_crds : toset([])
  depends_on = [
    module.helm_chart_cert_manager,
    module.helm_chart_external_secrets,
    module.helm_chart_flux2,
  ]

  api_version = "apiextensions.k8s.io/v1"
  kind        = "CustomResourceDefinition"

  metadata {
    name = each.value
  }

  lifecycle {
    postcondition {
      condition     = anytrue([for c in coalesce(try(self.object.status.conditions, null), []) : c.type == "Established" && c.status == "True"])
      error_message = "CRD ${each.value} is not Established yet. Verify operator status before applying security-keycloak-oidc."
    }
  }
}

# Fails fast if external-secrets cert-controller has not yet injected caBundle into validating webhooks.
data "kubernetes_resource" "external_secrets_webhooks" {
  for_each   = local.is_runtime_talos ? local.required_external_secrets_webhooks : toset([])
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
      error_message = "ValidatingWebhookConfiguration ${each.value} is missing an injected caBundle. Verify external-secrets-cert-controller before applying security-keycloak-oidc."
    }
  }
}
