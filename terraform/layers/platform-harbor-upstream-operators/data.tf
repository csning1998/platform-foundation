data "terraform_remote_state" "platform_harbor_upstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-frontend" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

ephemeral "vault_kv_secret_v2" "harbor_cluster" {
  mount = "secret"
  name  = local.harbor_kubeconfig_kv
}
