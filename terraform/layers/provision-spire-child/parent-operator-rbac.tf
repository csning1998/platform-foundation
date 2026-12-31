# Grants the SPIRE Parent spire-child operator JWT-SVID group exec access to spire-internal-server-0.
resource "kubernetes_role_v1" "spire_parent_operator" {
  metadata {
    name      = local.state.platform_spire_child.spire_child_endpoints.spire_parent_operator_group
    namespace = kubernetes_namespace_v1.spire_server.metadata[0].name
  }

  rule {
    api_groups     = [""]
    resources      = ["pods"]
    resource_names = [local.spire_child_chart.internal_server_pod]
    verbs          = ["get"]
  }

  # WebSocket exec authorizes get and SPDY exec authorizes create.
  rule {
    api_groups     = [""]
    resources      = ["pods/exec"]
    resource_names = [local.spire_child_chart.internal_server_pod]
    verbs          = ["get", "create"]
  }
}

resource "kubernetes_role_binding_v1" "spire_parent_operator" {
  metadata {
    name      = local.state.platform_spire_child.spire_child_endpoints.spire_parent_operator_group
    namespace = kubernetes_namespace_v1.spire_server.metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.spire_parent_operator.metadata[0].name
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = local.state.platform_spire_child.spire_child_endpoints.spire_parent_operator_group
  }
}
