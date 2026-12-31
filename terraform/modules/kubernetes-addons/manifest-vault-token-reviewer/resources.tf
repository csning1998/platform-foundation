
locals {
  auth_path = coalesce(var.token_review_config.auth_path, var.vault_auth_path)
  delegator_subjects = (
    length(var.token_review_config.delegator_subjects) > 0
    ? var.token_review_config.delegator_subjects
    : (var.reviewer_service_account != null ? [var.reviewer_service_account] : [])
  )
}

# This binding grants system:auth-delegator to each client ServiceAccount for Vault TokenReview authentication.
resource "kubernetes_cluster_role_binding_v1" "delegator" {
  for_each = {
    for subject in local.delegator_subjects :
    "${subject.namespace}/${subject.name}" => subject
  }

  metadata {
    name = "${each.value.namespace}-${each.value.name}-auth-delegator"
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "system:auth-delegator"
  }
  subject {
    kind      = "ServiceAccount"
    name      = each.value.name
    namespace = each.value.namespace
  }
}

resource "vault_kubernetes_auth_backend_config" "config" {
  backend              = local.auth_path
  kubernetes_host      = var.api_server_connection.host
  kubernetes_ca_cert   = var.api_server_connection.ca_cert
  disable_local_ca_jwt = true
}
