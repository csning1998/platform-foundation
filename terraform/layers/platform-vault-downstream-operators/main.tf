resource "terraform_data" "talos_inputs_validation" {
  count = local.is_runtime_talos ? 1 : 0

  lifecycle {
    precondition {
      condition     = var.operator_chart_versions != null
      error_message = "operator_chart_versions must be set when platform-vault-downstream-frontend uses a Kubernetes-native runtime."
    }
  }
}

# Installs cert-manager with startupapicheck and wait_for_jobs to verify webhook TLS, CA injection, and discovery.
module "helm_chart_cert_manager" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/helm-chart-cert-manager"
  depends_on = [terraform_data.talos_inputs_validation, ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.vault_downstream_operator_chart_repository.cert_manager
    version          = try(var.operator_chart_versions.cert_manager, null)
    namespace        = local.vault_downstream_talos_cluster.cluster_issuer.namespace
    mode             = "release"
    wait             = true
    timeout          = try(var.operator_chart_versions.timeout, null)
  }
}

# Fails fast in Layer 2 if any cert-manager CRD consumed by provision-vault-downstream-frontend is not Established.
data "kubernetes_resource" "required_crds" {
  for_each   = local.is_runtime_talos ? local.required_operator_crds : toset([])
  depends_on = [module.helm_chart_cert_manager]

  api_version = "apiextensions.k8s.io/v1"
  kind        = "CustomResourceDefinition"

  metadata {
    name = each.value
  }

  lifecycle {
    postcondition {
      condition     = anytrue([for c in coalesce(try(self.object.status.conditions, null), []) : c.type == "Established" && c.status == "True"])
      error_message = "CRD ${each.value} is not Established yet. Verify cert-manager status before applying provision-vault-downstream-frontend."
    }
  }
}
