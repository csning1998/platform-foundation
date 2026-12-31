
module "foundation_libvirt_resources" {
  source = "../../modules/kvm-provisioning/configure/foundation-resources"

  domain_suffix    = local.domain_suffix
  network_baseline = local.network_baseline
  service_catalog  = local.service_catalog
}

# This foundation layer materializes local SSH client configs because known_hosts waits for guest boot in later layers.
module "ssh_identity_bootstrap" {
  source  = "gitlab.com/csning1998-lab/ssh-identity-bootstrap/gitlab"
  version = "0.2.0"

  identity_hosts = module.foundation_libvirt_resources.ssh_identity.hosts
}

# The catalog module keys every entry by project_code, which this layer injects from owner_code.
locals {
  service_catalog            = { for name, s in var.service_catalog : name => merge(s, { project_code = var.foundation_identity.owner_code }) }
  clustermesh_exclude_tag    = "clustermesh-excluded"
  clustermesh_apiserver_port = 2379

  external_owner_quotas = {
    for owner, quota in var.external_owner_quotas : owner => {
      services   = quota.services
      cidr_index = quota.cidr_index
      cidr_blocks = [
        for index in range(quota.cidr_index.first, quota.cidr_index.last + 1) :
        cidrsubnet(local.network_baseline.cidr_block, local.network_baseline.cidr_subnet_bits, index)
      ]
      nat_cidr_blocks = [
        for index in range(quota.cidr_index.first, quota.cidr_index.last + 1) :
        cidrsubnet(local.network_baseline.cidr_block, local.network_baseline.cidr_subnet_bits, index - local.network_baseline.cidr_nat_offset)
      ]
    }
  }

  clustermesh_members = merge([
    for s_name, s in var.service_catalog : {
      for c_name, c in s.components :
      module.foundation_libvirt_resources.topology.identity[s_name][c_name].cluster_name => {
        cluster_name   = module.foundation_libvirt_resources.topology.identity[s_name][c_name].cluster_name
        cluster_id     = c.cidr_index
        runtime        = c.runtime
        service        = s_name
        component      = c_name
        vip            = module.foundation_libvirt_resources.topology.network[s_name][c_name].vip
        pod_cidr       = module.foundation_libvirt_resources.topology.network[s_name][c_name].pod_cidr
        service_cidr   = module.foundation_libvirt_resources.topology.network[s_name][c_name].service_cidr
        apiserver_port = local.clustermesh_apiserver_port
        domain         = "mesh.cilium.io"
      }
      if contains(module.foundation_libvirt_resources.topology.kubernetes_native_runtimes, c.runtime)
      && !contains(c.tags, local.clustermesh_exclude_tag)
    }
  ]...)

  allocated_cidr_indices = concat(
    flatten([for s in var.service_catalog : [for c in s.components : c.cidr_index]]),
    flatten([for quota in var.external_owner_quotas : range(quota.cidr_index.first, quota.cidr_index.last + 1)]),
  )

  allocated_service_names = concat(
    keys(var.service_catalog),
    flatten([for quota in var.external_owner_quotas : quota.services]),
  )
}

check "external_owner_quotas_disjoint" {
  assert {
    condition = alltrue([
      for quota in var.external_owner_quotas : (
        quota.cidr_index.first > local.network_baseline.cidr_nat_offset &&
        quota.cidr_index.last <= local.network_baseline.cidr_index_max
      )
    ])
    error_message = "External owner cidr_index ranges must lie within (${local.network_baseline.cidr_nat_offset}, ${local.network_baseline.cidr_index_max}]."
  }

  assert {
    condition     = length(local.allocated_cidr_indices) == length(distinct(local.allocated_cidr_indices))
    error_message = "Allocated cidr_index values collide across catalog components and external owner quotas."
  }

  assert {
    condition     = length(local.allocated_service_names) == length(distinct(local.allocated_service_names))
    error_message = "Allocated service names collide across catalog services and external owner quotas."
  }
}
