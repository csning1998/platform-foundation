
# Talos provider on_destroy graceful reset leaves NotReady Node objects; remove them before scaling re-checks health.
data "talos_cluster_health" "this" {
  depends_on = [
    talos_machine_configuration_apply.bootstrap,
    talos_machine_configuration_apply.secondary_0,
    talos_machine_configuration_apply.secondary_rest,
    talos_machine_bootstrap.this,
  ]

  client_configuration   = talos_machine_secrets.this.client_configuration
  control_plane_nodes    = values(local.network_hostonly_addresses)
  endpoints              = values(local.network_hostonly_addresses)
  skip_kubernetes_checks = var.talos_config.skip_kubernetes_checks

  timeouts = {
    read = var.talos_config.health_timeout
  }
}

# Fixed-size clusters combine control-plane and workload tasks to satisfy etcd quorum and resource constraints.
data "talos_machine_configuration" "this" {
  for_each = local.cluster_vm_config.nodes

  cluster_name       = var.cluster_identity.cluster_name
  machine_type       = "controlplane"
  cluster_endpoint   = local.cluster_endpoint
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  kubernetes_version = var.talos_config.kubernetes_version
  talos_version      = var.talos_config.talos_version

  config_patches = concat(
    local.storage_volume_patches,
    local.config_registry_patches,
    local.apiserver_authentication_patches,
    [
      yamlencode({
        machine = {
          # Explicitly set installer image URI to align installed image release with running ISO media version.
          install = {
            disk  = "/dev/vda"
            image = "${var.talos_config.installer_registry}/${var.talos_config.secureboot ? "metal-installer-secureboot" : "metal-installer"}/${var.talos_config.installer_schematic_id}:${var.talos_config.talos_version}"
          }
          # This block declares NAT with DHCP explicitly because adding network documents disables implicit DHCP elsewhere.
          network = {
            interfaces = concat(
              [{
                deviceSelector = { hardwareAddr = each.value.interfaces[0].mac }
                dhcp           = true
              }],
              [
                for iface in slice(each.value.interfaces, 2, length(each.value.interfaces)) : {
                  deviceSelector = { hardwareAddr = iface.mac }
                  dhcp           = false
                  addresses      = iface.addresses
                  # Bridge drops oversized frames without ICMP fragmentation-needed reply.
                  mtu = local.network_infrastructure.hostonly.mtu
                }
              ],
            )
          }
          # Pin kubelet node IP binding explicitly to the service subnet CIDR block.
          kubelet    = { nodeIP = { validSubnets = [local.network_primary.cidr_block] } }
          nodeLabels = { "platform.homelab-infra.dev/node-key" = each.key }
        }
        cluster = {
          network = merge(
            { cni = { name = "none" } },
            local.network_primary.pod_cidr != null ? { podSubnets = [local.network_primary.pod_cidr] } : {},
            local.network_primary.service_cidr != null ? { serviceSubnets = [local.network_primary.service_cidr] } : {},
          )
          proxy                          = { disabled = true }
          allowSchedulingOnControlPlanes = var.talos_config.allow_scheduling_on_control_planes
          etcd = {
            advertisedSubnets = [local.network_primary.cidr_block]
            # Raises heartbeat and election intervals to prevent spurious leader elections from hypervisor jitter.
            extraArgs = {
              "election-timeout"   = "2500"
              "heartbeat-interval" = "250"
            }
          }
          inlineManifests = local.config_inline_manifests
        }
      }),
      # This ResolverConfig uses the hostonly gateway dnsmasq to resolve platform hostnames absent from public DNS.
      yamlencode({
        apiVersion  = "v1alpha1"
        kind        = "ResolverConfig"
        nameservers = [{ address = local.network_infrastructure.hostonly.gateway }]
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "LinkAliasConfig"
        name       = local.network_hostonly_link.alias
        selector   = { match = "mac(link.permanent_addr) == \"${each.value.interfaces[1].mac}\"" }
      }),
      # This LinkConfig policy-routes hostonly replies through the hostonly gateway to keep host conntrack symmetric.
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "LinkConfig"
        name       = local.network_hostonly_link.alias
        up         = true
        mtu        = local.network_infrastructure.hostonly.mtu
        addresses  = [for address in each.value.interfaces[1].addresses : { address = address }]
        routes = concat(
          [for cidr in local.effective_bootstrap_config.platform_route_cidrs : { destination = cidr, gateway = local.network_infrastructure.hostonly.gateway, metric = 100 }],
          [
            { destination = local.network_primary.cidr_block, table = local.network_hostonly_link.route_table },
            { gateway = local.network_infrastructure.hostonly.gateway, table = local.network_hostonly_link.route_table },
          ],
        )
      }),
    ],
    # A rule without a destination prefix would also catch replies to pods, whose routes live in the main table alone.
    [
      for idx, cidr in local.effective_bootstrap_config.platform_route_cidrs : yamlencode({
        apiVersion = "v1alpha1"
        kind       = "RoutingRuleConfig"
        name       = tostring(local.network_hostonly_link.rule_priority + idx)
        src        = local.network_primary.cidr_block
        dst        = cidr
        table      = local.network_hostonly_link.route_table
      })
    ],
    [
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "Layer2VIPConfig"
        name       = local.network_primary.vip
        link       = local.network_hostonly_link.alias
      }),
    ],
  )
}
