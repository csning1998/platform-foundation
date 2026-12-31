
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
    security_vault_downstream_tenants  = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    security_vault_downstream_pki      = data.terraform_remote_state.security_vault_downstream_pki.outputs
    provision_harbor_upstream_frontend = data.terraform_remote_state.provision_harbor_upstream_frontend.outputs
  }
}

locals {
  foundation_kv_paths = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["cilium"]["hubble"]
}

# Root-level locals expose values that provider blocks cannot read from module outputs.
locals {
  vault_downstream_url   = local.state.security_vault_downstream_tenants.vault_downstream_url
  vault_pki_cert_path    = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
  harbor_robot_kv_path   = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].robot
  harbor_registry_mirror = local.state.provision_harbor_upstream_frontend.harbor_upstream_registry_mirror
}

# This map reuses the service-catalog segments shape consumed by platform-haproxy-frontend.
locals {
  network_segments_map = merge([
    for s_name, components in local.state.foundation_libvirt_resources.foundation_topology.identity : {
      for c_name, identity in components : identity.cluster_name => {
        identity = identity
        network  = local.state.foundation_libvirt_resources.foundation_topology.network[s_name][c_name]
        vip      = lookup(local.state.foundation_libvirt_resources.foundation_topology.infrastructure, identity.cluster_name, { service_vip_config = { vip = null } }).service_vip_config.vip
        s_name   = s_name
        c_name   = c_name
      }
    }
  ]...)


  network_map = { for k, v in local.network_segments_map : k => v.network }

  cilium_hubble_cluster_name     = local.state.foundation_libvirt_resources.foundation_topology.identity[var.talos_config.target_component.service][var.talos_config.target_component.component].cluster_name
  cilium_hubble_cluster_context  = local.network_segments_map[local.cilium_hubble_cluster_name]
  cilium_hubble_cluster_identity = local.cilium_hubble_cluster_context.identity
  cilium_hubble_cluster_pki      = local.state.foundation_libvirt_resources.foundation_pki.map["${local.cilium_hubble_cluster_context.s_name}-${local.cilium_hubble_cluster_context.c_name}"]
  # Cilium ClusterMesh caps cluster.name at 32 characters; platform-foundation-cilium-hubble is 33.
  cilium_mesh_cluster_name  = "${local.cilium_hubble_cluster_context.s_name}-${local.cilium_hubble_cluster_context.c_name}"
  clustermesh_apiserver_vip = cidrhost(local.cilium_hubble_cluster_context.network.cidr_block, local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.host_vip_offset + 2)

  # This filter excludes self-managed-lb clusters lacking an SSoT reservation, matching platform-haproxy-frontend.
  network_service_segments = [
    for name, seg in local.state.foundation_libvirt_resources.foundation_topology.segments : seg
    if seg.name != local.cilium_hubble_cluster_name && !contains(seg.tags, "self-managed-lb")
  ]

  # This map pairs sorted node keys positionally with foundation Bastion addresses.
  bastion_network_nodes = {
    for idx, key in sort(keys(var.node_config)) : key => {
      (local.state.foundation_libvirt_resources.foundation_bastion_network.network_name) = local.state.foundation_libvirt_resources.foundation_bastion_network.addresses[local.cilium_hubble_cluster_name][idx]
    }
  }
}

# Authenticates to Downstream Vault via SPIRE Parent JWT-SVID.
locals {
  terraform_operator_subject = { service = "cilium", component = "hubble" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
}
