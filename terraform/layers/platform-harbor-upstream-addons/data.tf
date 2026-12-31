
data "terraform_remote_state" "foundation_libvirt_resources" {
  backend = "http"
  config  = { address = "${local._state_base}/foundation-libvirt-resources" }
}

data "terraform_remote_state" "security_vault_downstream_tenants" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-tenants" }
}

data "terraform_remote_state" "security_vault_downstream_pki" {
  backend = "http"
  config  = { address = "${local._state_base}/security-vault-downstream-pki" }
}

data "terraform_remote_state" "platform_harbor_upstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-frontend" }
}

data "terraform_remote_state" "platform_harbor_upstream_operators" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-harbor-upstream-operators" }
}

ephemeral "vault_kv_secret_v2" "harbor_cluster" {
  mount = "secret"
  name  = local.harbor_kubeconfig_kv
}
