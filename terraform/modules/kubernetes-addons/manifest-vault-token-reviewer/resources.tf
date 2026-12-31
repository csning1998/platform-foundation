
locals {
  auth_path           = coalesce(var.token_review_config.auth_path, var.vault_auth_path)
  use_legacy_reviewer = length(var.token_review_config.delegator_subjects) == 0 && var.reviewer_service_account != null
  delegator_subjects = (
    length(var.token_review_config.delegator_subjects) > 0
    ? var.token_review_config.delegator_subjects
    : (var.reviewer_service_account != null ? [var.reviewer_service_account] : [])
  )
}

# Transitional Expand-Contract shim kept active for callers omitting token_review_config.delegator_subjects.
resource "kubernetes_service_account_v1" "vault_reviewer" {
  count = local.use_legacy_reviewer ? 1 : 0

  metadata {
    name      = var.reviewer_service_account.name
    namespace = var.reviewer_service_account.namespace
  }
}

resource "kubernetes_secret_v1" "vault_reviewer_token" {
  count = local.use_legacy_reviewer ? 1 : 0

  metadata {
    name      = var.reviewer_service_account.name
    namespace = var.reviewer_service_account.namespace
    annotations = {
      "kubernetes.io/service-account.name" = kubernetes_service_account_v1.vault_reviewer[0].metadata[0].name
    }
  }
  type = "kubernetes.io/service-account-token"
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
  backend                = local.auth_path
  kubernetes_host        = var.api_server_connection.host
  kubernetes_ca_cert     = var.api_server_connection.ca_cert
  token_reviewer_jwt     = local.use_legacy_reviewer ? kubernetes_secret_v1.vault_reviewer_token[0].data["token"] : null
  disable_iss_validation = local.use_legacy_reviewer ? true : null
  disable_local_ca_jwt   = true

  depends_on = [kubernetes_cluster_role_binding_v1.delegator]
}
