
locals {
  tenant_policy_paths = {
    for name, t in local.tenants : name => merge(
      merge([
        for kv_path in t.kv_paths : {
          "${vault_mount.kv.path}/data/${kv_path}/*" = {
            capabilities = ["create", "read", "update", "delete"]
          }
          "${vault_mount.kv.path}/metadata/${kv_path}/*" = {
            capabilities = ["create", "read", "update", "list", "delete"]
          }
        }
      ]...),
      merge([
        for kv_path in t.kv_read_paths : {
          "${vault_mount.kv.path}/data/${kv_path}"     = { capabilities = ["read"] }
          "${vault_mount.kv.path}/metadata/${kv_path}" = { capabilities = ["read"] }
        }
      ]...),
      merge([
        for pki_role in t.pki_roles : {
          "${local.downstream_vault_config.pki_mount_path}/issue/${pki_role}" = { capabilities = ["create", "update"] }
        }
      ]...)
    )
  }
}

locals {
  # These rules grant security-vault-downstream-pki mount access for node attestation, mesh, and external owner intermediates.
  operator_owner_pki_paths = merge([
    for mount in concat([local.node_pki_mount, "pki-mesh", "pki-leaf-keycloak-frontend", "pki-leaf-harbor-upstream-frontend"], [for o in local.external_owners : o.pki_mount_path]) : {
      "sys/mounts/${mount}"      = { capabilities = ["create", "read", "update", "delete"] }
      "sys/mounts/${mount}/tune" = { capabilities = ["read", "update"] }
      "${mount}/*"               = { capabilities = ["create", "read", "update", "delete", "list"] }
    }
  ]...)

  operator_policy_paths = merge(local.operator_owner_pki_paths, {
    "${vault_mount.kv.path}/data/${local.foundation_owner_code}/*" = {
      capabilities = ["create", "read", "update", "delete"]
    }
    "${vault_mount.kv.path}/metadata/${local.foundation_owner_code}/*" = {
      capabilities = ["create", "read", "update", "list", "delete"]
    }
    "${vault_mount.kv.path}/delete/${local.foundation_owner_code}/*"  = { capabilities = ["update"] }
    "${vault_mount.kv.path}/destroy/${local.foundation_owner_code}/*" = { capabilities = ["update"] }
    "${vault_mount.registry.path}/data/platform/*"                    = { capabilities = ["create", "read", "update", "delete", "patch"] }
    "${vault_mount.registry.path}/metadata/platform/*"                = { capabilities = ["create", "read", "update", "list", "delete"] }

    "sys/mounts/${local.downstream_vault_config.pki_mount_path}"      = { capabilities = ["create", "read", "update", "delete"] }
    "sys/mounts/${local.downstream_vault_config.pki_mount_path}/tune" = { capabilities = ["read", "update"] }
    "${local.downstream_vault_config.pki_mount_path}/*"               = { capabilities = ["create", "read", "update", "delete", "list"] }

    "sys/auth/oidc*"        = { capabilities = ["create", "read", "update", "delete", "sudo"] }
    "sys/mounts/auth/oidc*" = { capabilities = ["create", "read", "update", "delete", "sudo"] }
    "auth/oidc/*"           = { capabilities = ["create", "read", "update", "delete", "list"] }

    "sys/auth/kubernetes/*"        = { capabilities = ["create", "read", "update", "delete", "sudo"] }
    "sys/mounts/auth/kubernetes/*" = { capabilities = ["create", "read", "update", "sudo"] }
    "auth/kubernetes/*"            = { capabilities = ["create", "read", "update", "delete", "list"] }

    # This rule grants sudo on auth tune paths because Vault 2.2.0 requires it for provider read/write.
    "sys/auth"                                         = { capabilities = ["read"] }
    "sys/auth/${local.foundation_owner_code}-*"        = { capabilities = ["create", "read", "update", "delete", "sudo"] }
    "sys/mounts/auth/${local.foundation_owner_code}-*" = { capabilities = ["create", "read", "update", "sudo"] }
    "auth/${local.foundation_owner_code}-*"            = { capabilities = ["create", "read", "update", "delete", "list"] }

    "identity/group"            = { capabilities = ["create", "update"] }
    "identity/group/id/*"       = { capabilities = ["create", "read", "update", "delete"] }
    "identity/group/name/*"     = { capabilities = ["read", "delete"] }
    "identity/group-alias"      = { capabilities = ["create", "update"] }
    "identity/group-alias/id/*" = { capabilities = ["create", "read", "update", "delete"] }
    "sys/policies/acl/*"        = { capabilities = ["create", "read", "update", "delete"] }
  })
}
