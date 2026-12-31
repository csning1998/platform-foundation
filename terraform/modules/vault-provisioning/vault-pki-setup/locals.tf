
locals {
  vault_endpoint               = coalesce(var.vault_config.endpoint, var.vault_endpoint)
  bastion_pki_inter_mount_path = coalesce(var.vault_config.bastion_pki_inter_mount_path, var.bastion_pki_inter_mount_path)
  pki_api_base_url             = "${local.vault_endpoint}/v1/${vault_mount.pki_issuer.path}"

  issuer_key_bearing_issuer_ids = [
    for issuer_id, key_id in data.vault_pki_secret_backend_issuers.pki_issuer_issuers.key_info :
    issuer_id if key_id != ""
  ]
}
