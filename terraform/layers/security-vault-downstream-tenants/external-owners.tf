
# Each external owner entry scopes access by prefix, service names, and cidr_index range.
locals {
  _external_owner_quotas = local.state.foundation_libvirt_resources.foundation_external_owners.quotas
  _external_owners_platform_engineering_lab = {
    "opgitlab" = {
      executing_repository = "on-premise-gitlab"
      services             = local._external_owner_quotas["opgitlab"].services
      cidr_index           = local._external_owner_quotas["opgitlab"].cidr_index
    }
    "platform-observability" = {
      executing_repository = "platform-observability"
      services             = local._external_owner_quotas["platform-observability"].services
      cidr_index           = local._external_owner_quotas["platform-observability"].cidr_index
    }
  }
  _external_owners = merge(local._external_owners_platform_engineering_lab, local._external_owners_personal)
}

locals {
  network_baseline = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline
  node_pki_mount   = "pki-spire-node"

  external_owners = {
    for owner, o in local._external_owners : owner => {
      executing_repository = o.executing_repository
      services             = o.services
      cidr_blocks = [
        for index in range(o.cidr_index.first, o.cidr_index.last + 1) :
        cidrsubnet(local.network_baseline.cidr_block, local.network_baseline.cidr_subnet_bits, index)
      ]
      nat_cidr_blocks = [
        for index in range(o.cidr_index.first, o.cidr_index.last + 1) :
        cidrsubnet(local.network_baseline.cidr_block, local.network_baseline.cidr_subnet_bits, index - local.network_baseline.cidr_nat_offset)
      ]
      operator_role  = "${owner}-terraform-operator"
      workload_role  = "${owner}-workload"
      pki_mount_path = "pki-owner-${owner}"
    }
  }
}

# These checks enforce exclusive codes, services, and CIDRs because owner policies match path prefixes.
locals {
  # owner_codes reads owner keys per file because merge silently drops duplicate keys.
  owner_codes = concat(
    [local.foundation_owner_code],
    keys(local._external_owners_platform_engineering_lab),
    keys(local._external_owners_personal),
  )
  # reserved_owner_codes reserves spire for SPIRE IDs and ns for SPIRE Child Kubernetes workload IDs.
  reserved_owner_codes = concat(["spire", "ns"], keys(local.state.foundation_libvirt_resources.foundation_topology.identity))
  owner_code_conflicts = concat(
    [for code in distinct(local.owner_codes) : code if length([for c in local.owner_codes : c if c == code]) > 1],
    flatten([for a in local.owner_codes : [for b in local.owner_codes : "${a} prefixes ${b}" if a != b && startswith(b, "${a}-")]]),
    [for code in keys(local._external_owners) : "${code} is reserved" if contains(local.reserved_owner_codes, code)],
    [for code in keys(local._external_owners) : "${code} is malformed" if !can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", code))],
  )

  all_services = concat(
    keys(local.state.foundation_libvirt_resources.foundation_topology.identity),
    flatten([for o in local.external_owners : o.services]),
  )
  service_conflicts = [for s in distinct(local.all_services) : s if length([for x in local.all_services : x if x == s]) > 1]
  # Cross-owner prefix check avoids colliding with another owner's <owner>-* PKI role glob.
  service_prefix_conflicts = flatten([
    for owner, o in local.external_owners : [
      for service in o.services : [
        for code in local.owner_codes : "${owner}:${service} starts with ${code}-"
        if code != owner && startswith(service, "${code}-")
      ]
    ]
  ])

  all_cidr_blocks = concat(
    distinct(flatten([
      for service, components in local.state.foundation_libvirt_resources.foundation_topology.network : [
        for component, network in components : [network.cidr_block, network.nat_cidr_block]
      ]
    ])),
    flatten([for o in local.external_owners : concat(o.cidr_blocks, o.nat_cidr_blocks)]),
  )
  cidr_block_conflicts = [for c in distinct(local.all_cidr_blocks) : c if length([for x in local.all_cidr_blocks : x if x == c]) > 1]
}

resource "terraform_data" "external_owners_validation" {
  input = keys(local._external_owners)

  lifecycle {
    precondition {
      condition     = length(local.owner_code_conflicts) == 0
      error_message = "Owner codes MUST be unique, well formed, and outside the reserved names, and MUST NOT prefix one another: ${join(", ", local.owner_code_conflicts)}."
    }
    precondition {
      condition     = length(local.service_conflicts) == 0
      error_message = "Every service name MUST belong to exactly one owner: ${join(", ", local.service_conflicts)}."
    }
    precondition {
      condition     = length(local.service_prefix_conflicts) == 0
      error_message = "External service names MUST NOT start with another owner code followed by a hyphen: ${join(", ", local.service_prefix_conflicts)}."
    }
    precondition {
      condition     = length(local.cidr_block_conflicts) == 0
      error_message = "Every network MUST belong to exactly one owner: ${join(", ", local.cidr_block_conflicts)}."
    }
  }
}

locals {
  external_owner_policy_paths = {
    for owner, o in local.external_owners : owner => {
      operator = merge(
        {
          "sys/internal/ui/mounts/${vault_mount.kv.path}/*"       = { capabilities = ["read"] }
          "sys/internal/ui/mounts/${vault_mount.registry.path}/*" = { capabilities = ["read"] }

          "${vault_mount.kv.path}/data/${owner}/*"     = { capabilities = ["create", "read", "update", "delete", "patch"] }
          "${vault_mount.kv.path}/metadata/${owner}"   = { capabilities = ["list"] }
          "${vault_mount.kv.path}/metadata/${owner}/*" = { capabilities = ["create", "read", "update", "list", "delete"] }

          "${vault_mount.registry.path}/data/platform/vault-downstream/endpoints"          = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/vault-downstream/endpoints"      = { capabilities = ["read"] }
          "${vault_mount.registry.path}/data/platform/spire-child/endpoints"               = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/spire-child/endpoints"           = { capabilities = ["read"] }
          "${vault_mount.registry.path}/data/platform/harbor-upstream/registry-mirror"     = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/harbor-upstream/registry-mirror" = { capabilities = ["read"] }
          "${vault_mount.registry.path}/data/platform/pki/ca-chain"                        = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/pki/ca-chain"                    = { capabilities = ["read"] }
          "${vault_mount.registry.path}/data/platform/owners/${owner}"                     = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/owners/${owner}"                 = { capabilities = ["read"] }

          # This rule grants sudo on auth tune paths because Vault 2.2.0 requires it for provider read/write.
          "sys/auth"                   = { capabilities = ["read"] }
          "sys/auth/${owner}-*"        = { capabilities = ["create", "read", "update", "delete", "sudo"] }
          "sys/mounts/auth/${owner}-*" = { capabilities = ["create", "read", "update", "sudo"] }
          "auth/${owner}-*" = {
            capabilities = ["create", "read", "update", "delete", "list"]
            allowed_parameters = {
              "token_policies" = ["default", o.workload_role]
              "policies"       = ["default", o.workload_role]
              "*"              = []
            }
          }

          "${o.pki_mount_path}/issue/${owner}"     = { capabilities = ["create", "update"] }
          "${o.pki_mount_path}/sign/${owner}"      = { capabilities = ["create", "update"] }
          "${local.node_pki_mount}/issue/${owner}" = { capabilities = ["create", "update"] }
        },
        owner == "platform-observability" ? {
          "${vault_mount.registry.path}/data/platform/observability-targets/*"     = { capabilities = ["read"] }
          "${vault_mount.registry.path}/metadata/platform/observability-targets"   = { capabilities = ["list"] }
          "${vault_mount.registry.path}/metadata/platform/observability-targets/*" = { capabilities = ["read", "list"] }
        } : {},
      )

      workload = {
        "${vault_mount.kv.path}/data/${owner}/*"                                         = { capabilities = ["read"] }
        "${vault_mount.kv.path}/metadata/${owner}/*"                                     = { capabilities = ["read"] }
        "${vault_mount.registry.path}/data/platform/pki/ca-chain"                        = { capabilities = ["read"] }
        "${vault_mount.registry.path}/metadata/platform/pki/ca-chain"                    = { capabilities = ["read"] }
        "${vault_mount.registry.path}/data/platform/harbor-upstream/registry-mirror"     = { capabilities = ["read"] }
        "${vault_mount.registry.path}/metadata/platform/harbor-upstream/registry-mirror" = { capabilities = ["read"] }
        "${o.pki_mount_path}/issue/${owner}"                                             = { capabilities = ["create", "update"] }
        "${o.pki_mount_path}/sign/${owner}"                                              = { capabilities = ["create", "update"] }
      }
    }
  }
}

resource "vault_policy" "external_owner_operator" {
  provider = vault.downstream
  for_each = local.external_owners

  name   = each.value.operator_role
  policy = jsonencode({ path = local.external_owner_policy_paths[each.key].operator })
}

resource "vault_policy" "external_owner_workload" {
  provider = vault.downstream
  for_each = local.external_owners

  name   = each.value.workload_role
  policy = jsonencode({ path = local.external_owner_policy_paths[each.key].workload })
}
