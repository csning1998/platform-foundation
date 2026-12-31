
# This layer separates Harbor registry setup from OIDC in security-platform-oidc to run before Talos clusters.

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "platform_harbor_upstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-frontend" }
}

data "terraform_remote_state" "platform_harbor_upstream_addons" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-addons" }
}

ephemeral "vault_kv_secret_v2" "harbor_upstream" {
  provider = vault.downstream
  mount    = "secret"
  name     = local.downstream_kv_paths["harbor-upstream"]["frontend"].app
}

# This resource generates robot passwords to keep Harbor accounts and Downstream Vault credentials synchronized.
ephemeral "random_password" "robot_secret" {
  for_each = toset(["helm_puller", "helm_pusher"])

  length      = 32
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}
