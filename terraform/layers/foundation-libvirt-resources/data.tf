
# parent-group-governance publishes domain_suffix, stage_domains, and network allocation baselines in Bastion Vault.
data "vault_generic_secret" "registry_platform_network_allocation" {
  path = "registry/platform/network/allocation"
}

locals {
  network_allocation   = nonsensitive(data.vault_generic_secret.registry_platform_network_allocation.data)
  domain_suffix        = local.network_allocation["domain_suffix"]
  bastion_publish_cidr = local.network_allocation["bastion_publish_cidr"]
  stage_domains        = jsondecode(local.network_allocation["stage_domains"])
  network_baseline = merge(
    jsondecode(local.network_allocation["network_baseline"]),
    {
      cidr_block           = local.network_allocation["network_cidr"]
      pod_network_cidr     = local.network_allocation["pod_network_cidr"]
      service_network_cidr = local.network_allocation["service_network_cidr"]
    }
  )
}

check "network_allocation_stage_domains" {
  assert {
    condition = alltrue([
      for s in var.service_catalog : contains(local.stage_domains, "${s.stage}.${local.domain_suffix}")
    ])
    error_message = "Every catalog service stage domain must appear in registry stage_domains (${join(", ", local.stage_domains)})."
  }
}
