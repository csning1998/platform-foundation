
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    platform_vault_downstream_frontend = data.terraform_remote_state.platform_vault_downstream_frontend.outputs
    security_vault_downstream_tenants  = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
  }
  foundation_owner_code = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
}

# nonsensitive() strips the Vault provider sensitive mark from non-secret JSON-encoded registry entries.
locals {
  registry_bastion = {
    for field, value in nonsensitive(data.vault_generic_secret.registry_bastion.data) : field => jsondecode(value)
  }
  bastion_pki_downstream          = local.registry_bastion.pki.constrained_intermediates["pki-intermediate-vault-downstream"]
  bastion_pki_platform            = local.registry_bastion.pki.constrained_intermediates["pki-leaf-platform"]
  bastion_pki_downstream_cert_pem = local.bastion_pki_downstream.issuer_certs[local.bastion_pki_downstream.root_ca_id]
  bastion_pki_platform_cert_pem   = local.bastion_pki_platform.issuer_certs[local.bastion_pki_platform.root_ca_id]
}

locals {
  downstream_vault = {
    endpoint       = local.state.platform_vault_downstream_frontend.vault_downstream_endpoint.address
    pki_mount_path = local.state.platform_vault_downstream_frontend.pki_identity.intermediate_mount_path
  }
  pki_lease_ttl_seconds = 60 * 60 * 24 * 365
  domain_suffix         = local.state.foundation_libvirt_resources.foundation_network_global.domain_suffix
}

locals {
  # downstream_pki_services limits Downstream Vault PKI roles to workloads without a platform-layer PKI role.
  downstream_pki_services = toset(["keycloak-frontend", "harbor-upstream-frontend"])

  # pki_roles merges workload roles with OIDC management roles mapped to policies in security-platform-oidc and on-prem GitLab.
  pki_roles = merge(
    {
      for key, item in local.state.foundation_libvirt_resources.foundation_pki.map : key => {
        name            = "${local.foundation_owner_code}-${key}"
        auth_method     = item.auth_config.method
        auth_path       = item.auth_config.path
        allowed_domains = item.dns_san
        ou              = item.ou
        max_ttl         = 60 * 60 * 24 * 90
        ttl             = 60 * 60 * 24 * 30
      }
      if contains(local.downstream_pki_services, key)
    },
    {
      "oidc-admin" = {
        name            = "oidc-admin"
        auth_method     = "oidc"
        auth_path       = "oidc"
        allowed_domains = [local.domain_suffix]
        ou              = ["infrastructure"]
        max_ttl         = 60 * 60 * 24 * 365
        ttl             = 60 * 60 * 24 * 30
      }
      "oidc-auditor" = {
        name            = "oidc-auditor"
        auth_method     = "oidc"
        auth_path       = "oidc"
        allowed_domains = [local.domain_suffix]
        ou              = ["compliance"]
        max_ttl         = 60 * 60 * 24 * 365
        ttl             = 60 * 60 * 24 * 30
      }
      "oidc-developer" = {
        name            = "oidc-developer"
        auth_method     = "oidc"
        auth_path       = "oidc"
        allowed_domains = [local.domain_suffix]
        ou              = ["development"]
        max_ttl         = 60 * 60 * 24 * 7
        ttl             = 60 * 60 * 24
      }
    }
  )

  management_identities = toset(["oidc-admin", "oidc-auditor", "oidc-developer"])

  workload_identity_extra_rules = {
    "oidc-admin" = {
      "secret/metadata/"                                 = { capabilities = ["list"] }
      "secret/metadata/${local.foundation_owner_code}/"  = { capabilities = ["list"] }
      "secret/data/${local.foundation_owner_code}/*"     = { capabilities = ["create", "update", "read", "delete", "list"] }
      "secret/metadata/${local.foundation_owner_code}/*" = { capabilities = ["list", "read", "delete"] }
      "auth/token/lookup-self"                           = { capabilities = ["read"] }
      "identity/lookup/entity"                           = { capabilities = ["read", "update"] }
    }
    "oidc-auditor" = {
      "secret/metadata/*"                            = { capabilities = ["list", "read"] }
      "secret/data/${local.foundation_owner_code}/*" = { capabilities = ["read", "list"] }
      "sys/audit"                                    = { capabilities = ["read"] }
      "sys/policies/acl"                             = { capabilities = ["list", "read"] }
    }
    "oidc-developer" = {
      "secret/data/${local.foundation_owner_code}/applications/*"     = { capabilities = ["create", "update", "read", "delete", "list"] }
      "secret/metadata/${local.foundation_owner_code}/applications/*" = { capabilities = ["list", "read"] }
    }
  }
}

# Authenticates the Downstream Vault operator via a SPIRE Parent JWT-SVID.
locals {
  terraform_operator_subject = { service = "vault-downstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
}
