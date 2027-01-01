# Four-layer native Kubernetes and Cilium isolation for external owners registering L2 VIPs.
resource "kubernetes_namespace_v1" "owner_l2_announcement" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  metadata {
    name   = local.owner_l2_namespaces[each.key]
    labels = local.owner_l2_labels[each.key]
  }
}

resource "kubernetes_service_account_v1" "owner_l2_announcement" {
  for_each = local.owner_l2_quotas

  metadata {
    name      = local.owner_l2_namespaces[each.key]
    namespace = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
  }
}

resource "kubernetes_role_v1" "owner_l2_announcement" {
  for_each = local.owner_l2_quotas

  metadata {
    name      = local.owner_l2_namespaces[each.key]
    namespace = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
  }

  rule {
    api_groups = [""]
    resources  = ["services"]
    verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }

  rule {
    api_groups = ["discovery.k8s.io"]
    resources  = ["endpointslices"]
    verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }
}

resource "kubernetes_role_binding_v1" "owner_l2_announcement" {
  for_each = local.owner_l2_quotas

  metadata {
    name      = local.owner_l2_namespaces[each.key]
    namespace = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.owner_l2_announcement[each.key].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.owner_l2_announcement[each.key].metadata[0].name
    namespace = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
  }
}

resource "kubernetes_manifest" "owner_lb_ip_pool" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata = {
      name = local.owner_l2_namespaces[each.key]
    }
    spec = {
      serviceSelector = {
        matchLabels = merge(local.owner_l2_labels[each.key], {
          "io.kubernetes.service.namespace" = local.owner_l2_namespaces[each.key]
        })
      }
      blocks = [for cidr in each.value.cidr_blocks : { cidr = cidr }]
    }
  }
}

resource "kubernetes_manifest" "owner_l2_announcement_policy" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata = {
      name = local.owner_l2_namespaces[each.key]
    }
    spec = {
      serviceSelector = {
        matchLabels = merge(local.owner_l2_labels[each.key], {
          "io.kubernetes.service.namespace" = local.owner_l2_namespaces[each.key]
        })
      }
      loadBalancerIPs = true
    }
  }
}

resource "kubernetes_manifest" "owner_service_admission_policy" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "admissionregistration.k8s.io/v1"
    kind       = "ValidatingAdmissionPolicy"
    metadata = {
      name = "${local.owner_l2_namespaces[each.key]}-services"
    }
    spec = {
      failurePolicy = "Fail"
      matchConstraints = {
        resourceRules = [{
          apiGroups   = [""]
          apiVersions = ["v1"]
          operations  = ["CREATE", "UPDATE"]
          resources   = ["services"]
        }]
      }
      validations = local.owner_admission_policies[each.key].service_validations
    }
  }
}

resource "kubernetes_manifest" "owner_service_admission_binding" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "admissionregistration.k8s.io/v1"
    kind       = "ValidatingAdmissionPolicyBinding"
    metadata = {
      name = "${local.owner_l2_namespaces[each.key]}-services"
    }
    spec = {
      policyName        = kubernetes_manifest.owner_service_admission_policy[each.key].manifest.metadata.name
      validationActions = ["Deny"]
      matchResources = {
        namespaceSelector = {
          matchLabels = {
            "kubernetes.io/metadata.name" = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_manifest" "owner_endpointslice_admission_policy" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "admissionregistration.k8s.io/v1"
    kind       = "ValidatingAdmissionPolicy"
    metadata = {
      name = "${local.owner_l2_namespaces[each.key]}-endpointslices"
    }
    spec = {
      failurePolicy = "Fail"
      matchConstraints = {
        resourceRules = [{
          apiGroups   = ["discovery.k8s.io"]
          apiVersions = ["v1"]
          operations  = ["CREATE", "UPDATE"]
          resources   = ["endpointslices"]
        }]
      }
      validations = local.owner_admission_policies[each.key].endpointslice_validations
    }
  }
}

resource "kubernetes_manifest" "owner_endpointslice_admission_binding" {
  depends_on = [ephemeral.talos_cluster_health.this]
  for_each   = local.owner_l2_quotas

  manifest = {
    apiVersion = "admissionregistration.k8s.io/v1"
    kind       = "ValidatingAdmissionPolicyBinding"
    metadata = {
      name = "${local.owner_l2_namespaces[each.key]}-endpointslices"
    }
    spec = {
      policyName        = kubernetes_manifest.owner_endpointslice_admission_policy[each.key].manifest.metadata.name
      validationActions = ["Deny"]
      matchResources = {
        namespaceSelector = {
          matchLabels = {
            "kubernetes.io/metadata.name" = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_resource_quota_v1" "owner_l2_announcement" {
  for_each = local.owner_l2_quotas

  metadata {
    name      = local.owner_l2_namespaces[each.key]
    namespace = kubernetes_namespace_v1.owner_l2_announcement[each.key].metadata[0].name
  }

  spec {
    hard = {
      "services"                              = tostring(max(length(each.value.services) * 4, 4))
      "services.loadbalancers"                = tostring(max(length(each.value.services) * 4, 4))
      "count/endpointslices.discovery.k8s.io" = tostring(max(length(each.value.services) * 4, 4))
    }
  }
}
