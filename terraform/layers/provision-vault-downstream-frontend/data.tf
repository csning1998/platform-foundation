
# This file declares remote states shared by both runtimes while Talos-only resources live in runtime-talos.tf.
data "terraform_remote_state" "platform_vault_downstream_frontend" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-vault-downstream-frontend" }
}

data "terraform_remote_state" "platform_vault_downstream_operators" {
  backend = "http"
  config  = { address = "${local._state_base}/platform-vault-downstream-operators" }
}

data "terraform_remote_state" "foundation_libvirt_resources" {
  backend = "http"
  config  = { address = "${local._state_base}/foundation-libvirt-resources" }
}
