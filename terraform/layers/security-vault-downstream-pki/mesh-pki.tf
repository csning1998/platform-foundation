
# Dedicated leaf-only PKI mount issuing Cilium ClusterMesh and Hubble certificates per member cluster.
locals {
  mesh_pki_mount_path  = "pki-mesh"
  mesh_pki_common_name = "Platform ClusterMesh Leaf Intermediate CA"
  mesh_members         = local.state.foundation_libvirt_resources.foundation_clustermesh.members
}

resource "vault_mount" "mesh" {
  provider = vault.downstream

  path                      = local.mesh_pki_mount_path
  type                      = "pki"
  description               = local.mesh_pki_common_name
  default_lease_ttl_seconds = local.pki_lease_ttl_seconds
  max_lease_ttl_seconds     = local.pki_lease_ttl_seconds
}

resource "vault_pki_secret_backend_intermediate_cert_request" "mesh" {
  provider = vault.downstream

  backend     = vault_mount.mesh.path
  type        = "internal"
  common_name = local.mesh_pki_common_name
  key_type    = "ec"
  key_bits    = 256
  key_name    = "issuer-ec256-${vault_mount.mesh.accessor}"
}

resource "vault_pki_secret_backend_root_sign_intermediate" "mesh" {
  provider   = vault.downstream
  depends_on = [module.vault_pki_setup]

  backend              = module.vault_pki_setup.pki_issuer.mount_path
  issuer_ref           = "default"
  csr                  = vault_pki_secret_backend_intermediate_cert_request.mesh.csr
  common_name          = local.mesh_pki_common_name
  format               = "pem"
  ttl                  = local.pki_lease_ttl_seconds
  exclude_cn_from_sans = true
  max_path_length      = 0

  lifecycle {
    replace_triggered_by = [terraform_data.downstream_ec_issuer_trigger]
  }
}

resource "vault_pki_secret_backend_intermediate_set_signed" "mesh" {
  provider = vault.downstream

  backend     = vault_mount.mesh.path
  certificate = vault_pki_secret_backend_root_sign_intermediate.mesh.certificate
}

resource "vault_pki_secret_backend_config_issuers" "mesh" {
  provider = vault.downstream

  backend                       = vault_mount.mesh.path
  default                       = vault_pki_secret_backend_intermediate_set_signed.mesh.imported_issuers[0]
  default_follows_latest_issuer = false
}

resource "vault_pki_secret_backend_config_urls" "mesh" {
  provider = vault.downstream

  backend                 = vault_mount.mesh.path
  issuing_certificates    = ["${local.downstream_vault.endpoint}/v1/${vault_mount.mesh.path}/ca"]
  crl_distribution_points = ["${local.downstream_vault.endpoint}/v1/${vault_mount.mesh.path}/crl"]
}

resource "vault_pki_secret_backend_role" "mesh" {
  provider   = vault.downstream
  for_each   = local.mesh_members
  depends_on = [vault_pki_secret_backend_config_issuers.mesh]

  backend = vault_mount.mesh.path
  name    = each.key
  allowed_domains = [
    "admin-${each.value.service}-${each.value.component}",
    "local-${each.value.service}-${each.value.component}",
    "remote-${each.value.service}-${each.value.component}",
    "clustermesh-apiserver.kube-system.svc",
    "*.${each.value.domain}",
    "*.${each.value.service}-${each.value.component}.hubble-grpc.cilium.io",
    "hubble-grpc.cilium.io",
    "*.hubble-relay.cilium.io",
    "hubble-relay.cilium.io",
  ]
  allow_glob_domains = true
  allow_subdomains   = false
  allow_bare_domains = true
  allow_ip_sans      = true
  allow_any_name     = false
  enforce_hostnames  = false
  require_cn         = true

  key_type    = "ec"
  key_bits    = 256
  key_usage   = ["DigitalSignature"]
  server_flag = true
  client_flag = true

  max_ttl = 60 * 60 * 24 * 90
  ttl     = 60 * 60 * 24 * 30
}

output "mesh_pki" {
  description = "ClusterMesh leaf PKI mount path, public intermediate CA certificate, and per-member role names."
  value = {
    mount_path  = vault_mount.mesh.path
    ca_cert_pem = vault_pki_secret_backend_root_sign_intermediate.mesh.certificate
    role_names  = { for name, role in vault_pki_secret_backend_role.mesh : name => role.name }
  }
}
