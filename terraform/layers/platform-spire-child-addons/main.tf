# Installs cert-manager with startupapicheck and wait_for_jobs to verify webhook TLS, CA injection, and discovery.
module "helm_chart_cert_manager" {
  source     = "../../modules/kubernetes-addons/helm-chart-cert-manager"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.spire_child_chart_repository.cert_manager
    version          = var.chart_versions.cert_manager
    namespace        = local.spire_child_cert_manager_namespace
    mode             = "release"
    wait             = true
  }
}

# spire-crds templates contain only cluster-scoped CRDs; kube-system holds release metadata without pre-creating spire-server.
resource "helm_release" "spire_crds" {
  depends_on = [ephemeral.talos_cluster_health.this]

  name             = "spire-crds"
  repository       = local.spire_child_chart_repository.spire_crds
  chart            = "spire-crds"
  version          = var.chart_versions.spire_crds
  namespace        = local.spire_child_crds_namespace
  create_namespace = false
  wait             = true
}

# Fails fast in Layer 2 if Cilium, cert-manager, or SPIRE CRDs are not Established yet.
data "kubernetes_resource" "required_crds" {
  for_each = local.required_crds
  depends_on = [
    module.helm_chart_cert_manager,
    helm_release.spire_crds,
  ]

  api_version = "apiextensions.k8s.io/v1"
  kind        = "CustomResourceDefinition"

  metadata {
    name = each.value
  }

  lifecycle {
    postcondition {
      condition     = anytrue([for c in coalesce(try(self.object.status.conditions, null), []) : c.type == "Established" && c.status == "True"])
      error_message = "CRD ${each.value} is not Established yet. Verify cluster addons before applying provision-spire-child."
    }
  }
}
