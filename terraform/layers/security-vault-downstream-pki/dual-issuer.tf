
# Secondary ML-DSA-87 issuer on the Downstream issuing mount; default issuer remains EC.
resource "vault_pki_secret_backend_intermediate_cert_request" "downstream_ml_dsa" {
  provider = vault.downstream

  backend       = module.vault_pki_setup.pki_issuer.mount_path
  type          = "internal"
  common_name   = local.state.platform_vault_downstream_frontend.pki_identity.intermediate_ca_common_name
  key_type      = "ml-dsa"
  parameter_set = "ml-dsa-87"
  key_name      = "issuer-mldsa87-${module.vault_pki_setup.pki_issuer.mount_path}"
}

resource "vault_pki_secret_backend_root_sign_intermediate" "downstream_ml_dsa" {
  provider = vault.bastion

  backend              = local.bastion_pki_downstream.mount_path
  csr                  = vault_pki_secret_backend_intermediate_cert_request.downstream_ml_dsa.csr
  common_name          = local.state.platform_vault_downstream_frontend.pki_identity.intermediate_ca_common_name
  alt_names            = [local.state.platform_vault_downstream_frontend.listener_identity.common_name]
  format               = "pem"
  ttl                  = local.pki_lease_ttl_seconds
  exclude_cn_from_sans = true
  issuer_ref           = "ml-dsa-87"
}

resource "vault_pki_secret_backend_intermediate_set_signed" "downstream_ml_dsa" {
  provider   = vault.downstream
  depends_on = [module.vault_pki_setup]

  backend     = module.vault_pki_setup.pki_issuer.mount_path
  certificate = vault_pki_secret_backend_root_sign_intermediate.downstream_ml_dsa.certificate
}

resource "vault_pki_secret_backend_issuer" "downstream_ml_dsa" {
  provider = vault.downstream

  backend                 = module.vault_pki_setup.pki_issuer.mount_path
  issuer_ref              = vault_pki_secret_backend_intermediate_set_signed.downstream_ml_dsa.imported_issuers[0]
  issuer_name             = "ml-dsa-87"
  issuing_certificates    = ["${local.downstream_vault.endpoint}/v1/${module.vault_pki_setup.pki_issuer.mount_path}/issuer/ml-dsa-87/der"]
  crl_distribution_points = ["${local.downstream_vault.endpoint}/v1/${module.vault_pki_setup.pki_issuer.mount_path}/issuer/ml-dsa-87/crl/der"]
}
