
# Dedicated leaf-only PKI mounts (max_path_length = 0) split per platform service under Downstream Vault.
locals {
  downstream_leaf_mounts = {
    for key in local.downstream_pki_services : key => {
      mount_path      = "pki-leaf-${key}"
      common_name     = "Platform ${key} Leaf Intermediate CA"
      allowed_domains = local.state.foundation_libvirt_resources.foundation_pki.map[key].dns_san
      ou              = local.state.foundation_libvirt_resources.foundation_pki.map[key].ou
    }
  }
}

resource "vault_mount" "leaf" {
  provider = vault.downstream
  for_each = local.downstream_leaf_mounts

  path                      = each.value.mount_path
  type                      = "pki"
  description               = each.value.common_name
  default_lease_ttl_seconds = local.pki_lease_ttl_seconds
  max_lease_ttl_seconds     = local.pki_lease_ttl_seconds
}

resource "vault_pki_secret_backend_intermediate_cert_request" "leaf" {
  provider = vault.downstream
  for_each = local.downstream_leaf_mounts

  backend     = vault_mount.leaf[each.key].path
  type        = "internal"
  common_name = each.value.common_name
  key_type    = "ec"
  key_bits    = 256
  key_name    = "issuer-ec256-${vault_mount.leaf[each.key].accessor}"
}

resource "vault_pki_secret_backend_root_sign_intermediate" "leaf" {
  provider   = vault.downstream
  for_each   = local.downstream_leaf_mounts
  depends_on = [module.vault_pki_setup]

  backend               = module.vault_pki_setup.pki_issuer.mount_path
  issuer_ref            = "default"
  csr                   = vault_pki_secret_backend_intermediate_cert_request.leaf[each.key].csr
  common_name           = each.value.common_name
  format                = "pem"
  ttl                   = local.pki_lease_ttl_seconds
  exclude_cn_from_sans  = true
  max_path_length       = 0
  permitted_dns_domains = each.value.allowed_domains

  lifecycle {
    replace_triggered_by = [terraform_data.downstream_ec_issuer_trigger]
  }
}

resource "vault_pki_secret_backend_intermediate_set_signed" "leaf" {
  provider = vault.downstream
  for_each = local.downstream_leaf_mounts

  backend     = vault_mount.leaf[each.key].path
  certificate = vault_pki_secret_backend_root_sign_intermediate.leaf[each.key].certificate
}

resource "vault_pki_secret_backend_config_issuers" "leaf" {
  provider = vault.downstream
  for_each = local.downstream_leaf_mounts

  backend                       = vault_mount.leaf[each.key].path
  default                       = vault_pki_secret_backend_intermediate_set_signed.leaf[each.key].imported_issuers[0]
  default_follows_latest_issuer = false
}

resource "vault_pki_secret_backend_role" "leaf" {
  provider   = vault.downstream
  for_each   = local.downstream_leaf_mounts
  depends_on = [vault_pki_secret_backend_config_issuers.leaf]

  backend            = vault_mount.leaf[each.key].path
  name               = "${local.foundation_owner_code}-${each.key}"
  allowed_domains    = each.value.allowed_domains
  allow_bare_domains = true
  allow_subdomains   = false
  allow_glob_domains = false
  allow_ip_sans      = true
  allow_any_name     = false
  enforce_hostnames  = true
  require_cn         = true

  key_type    = "ec"
  key_bits    = 256
  key_usage   = ["DigitalSignature"]
  server_flag = true
  client_flag = true

  max_ttl = 60 * 60 * 24 * 90
  ttl     = 60 * 60 * 24 * 30
  ou      = each.value.ou
}

output "leaf_pki_mounts" {
  description = "Per-service leaf-only PKI mounts (max_path_length = 0) and role names."
  value = {
    for key, spec in local.downstream_leaf_mounts : key => {
      mount_path = vault_mount.leaf[key].path
      role_name  = vault_pki_secret_backend_role.leaf[key].name
    }
  }
}
