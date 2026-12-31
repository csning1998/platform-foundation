
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    platform_cilium_hubble            = data.terraform_remote_state.platform_cilium_hubble.outputs
    platform_cilium_hubble_operators  = data.terraform_remote_state.platform_cilium_hubble_operators.outputs
    foundation_libvirt_resources      = data.terraform_remote_state.foundation_libvirt_resources.outputs
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
  }
}

locals {
  cilium_hubble_cluster_issuer   = local.state.platform_cilium_hubble.talos_cluster.cluster_issuer
  cilium_hubble_mesh_issuer      = local.state.platform_cilium_hubble.talos_cluster.mesh_cluster_issuer
  cilium_hubble_external_secrets = local.state.platform_cilium_hubble.talos_cluster.external_secrets
  cilium_hubble_flux             = local.state.platform_cilium_hubble_operators.flux
  foundation_infrastructure_map  = local.state.foundation_libvirt_resources.foundation_topology.infrastructure
  foundation_owner_code          = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
}

locals {
  cilium_hubble_kubeconfig   = yamldecode(base64decode(ephemeral.vault_kv_secret_v2.cilium_hubble.data["content_b64"]))
  cilium_hubble_cluster_info = local.cilium_hubble_kubeconfig.clusters[0].cluster
  cilium_hubble_user_info    = local.cilium_hubble_kubeconfig.users[0].user

  cilium_hubble_api_server_connection = {
    host               = local.cilium_hubble_cluster_info.server
    ca_cert            = base64decode(local.cilium_hubble_cluster_info["certificate-authority-data"])
    client_certificate = base64decode(local.cilium_hubble_user_info["client-certificate-data"])
    client_key         = base64decode(local.cilium_hubble_user_info["client-key-data"])
  }
}

# Exclude the Cilium cluster segment from Service generation to prevent circular routing dependencies and self-referential load balancing.
locals {
  cilium_cluster_name = local.state.foundation_libvirt_resources.foundation_topology.identity["cilium"]["hubble"].cluster_name

  # Restrict to Kubernetes-native runtimes to avoid double-owning external VIPs managed by platform-haproxy-frontend.
  kubernetes_native_runtimes = local.state.foundation_libvirt_resources.foundation_topology.kubernetes_native_runtimes

  # Skip entries without a VIP, without backends, or tagged self-managed-lb to avoid API failures and duplicate announcements.
  fronted_segments = {
    for key, seg in local.foundation_infrastructure_map : key => seg
    if key != local.cilium_cluster_name
    && !contains(seg.service_vip_config.tags, "self-managed-lb")
    && contains(local.kubernetes_native_runtimes, seg.runtime)
    && seg.service_vip_config.vip != null
    && length(seg.backend_servers) > 0
  }

  # This label binds generated Services to Cilium IPAM pools and L2 policies to isolate allocations from unmanaged workloads.
  l2_announcement_label_key = "platform.io/l2-announcement-owner"
  l2_announcement_label = {
    (local.l2_announcement_label_key) = local.foundation_owner_code
  }

  owner_l2_quotas = local.state.foundation_libvirt_resources.foundation_external_owners.quotas
  owner_l2_namespaces = {
    for owner, _ in local.owner_l2_quotas : owner => "${owner}-l2-announcement"
  }
  owner_l2_labels = {
    for owner, _ in local.owner_l2_quotas : owner => {
      (local.l2_announcement_label_key) = owner
    }
  }
  owner_cidr_checks = {
    for owner, quota in local.owner_l2_quotas : owner => join(
      " || ",
      [for cidr in quota.cidr_blocks : "cidr('${cidr}').containsIP(addr)"]
    )
  }
  owner_admission_policies = {
    for owner, quota in local.owner_l2_quotas : owner => {
      service_validations = [
        {
          expression = "!has(object.spec.externalIPs) || size(object.spec.externalIPs) == 0"
          message    = "spec.externalIPs is forbidden in ${owner}-l2-announcement."
        },
        {
          expression = "!has(object.spec.selector) || size(object.spec.selector) == 0"
          message    = "spec.selector must be empty in ${owner}-l2-announcement."
        },
        {
          expression = "(!has(object.spec.loadBalancerIP) || object.spec.loadBalancerIP == '' || [object.spec.loadBalancerIP].all(addr, ${local.owner_cidr_checks[owner]})) && (!has(object.metadata.annotations) || !('io.cilium/lb-ipam-ips' in object.metadata.annotations) || object.metadata.annotations['io.cilium/lb-ipam-ips'].split(',').map(ip, ip.trim()).all(addr, ${local.owner_cidr_checks[owner]})) && (!has(object.metadata.annotations) || !('lbipam.cilium.io/ips' in object.metadata.annotations) || object.metadata.annotations['lbipam.cilium.io/ips'].split(',').map(ip, ip.trim()).all(addr, ${local.owner_cidr_checks[owner]}))"
          message    = "Service LoadBalancer IPv4 addresses must stay within approved CIDRs for ${owner}."
        },
      ]
      endpointslice_validations = [
        {
          expression = "object.addressType == 'IPv4' && (!has(object.endpoints) || object.endpoints.all(ep, ep.addresses.all(addr, ${local.owner_cidr_checks[owner]})))"
          message    = "EndpointSlice IPv4 addresses must stay within approved CIDRs for ${owner}."
        },
      ]
    }
  }

  clustermesh_apiserver_vip = cidrhost(
    local.state.foundation_libvirt_resources.foundation_topology.network["cilium"]["hubble"].cidr_block,
    local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.host_vip_offset + 2
  )
}

# Authenticates this component operator to Downstream Vault with a SPIRE Parent JWT-SVID.
locals {
  terraform_operator_subject = { service = "cilium", component = "hubble" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
}
