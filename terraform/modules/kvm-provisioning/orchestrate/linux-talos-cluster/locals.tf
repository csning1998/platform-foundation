
# Cluster Topology
locals {
  cluster_naming_map = {
    for idx, key in sort(keys(var.node_config)) : key => "${var.cluster_identity.node_name_prefix}-${format("%02d", idx)}"
  }
  cluster_nodes = {
    for key, spec in var.node_config : local.cluster_naming_map[key] => spec
  }

  cluster_sorted_keys    = sort(keys(local.cluster_nodes))
  cluster_bootstrap_key  = local.cluster_sorted_keys[0]
  cluster_secondary_keys = slice(local.cluster_sorted_keys, 1, length(local.cluster_sorted_keys))
}

# Network Infrastructure & Service Routing
locals {
  network_primary            = var.cluster_network_map[var.cluster_identity.cluster_name]
  network_infrastructure     = var.network_infrastructure_map[var.cluster_identity.cluster_name]
  network_hostonly_addresses = module.linux_talos_domain.hostonly_addresses

  # network_hostonly_link places rule priorities ahead of main (32766) and uses table 100 outside reserved tables 253..255.
  network_hostonly_link = {
    alias         = "hostonly"
    route_table   = "100"
    rule_priority = 1000
  }

  network_service_segments = [
    for seg in var.network_service_segments : merge(seg, {
      node_ips = { for name, spec in local.cluster_nodes : name => cidrhost(seg.cidr, spec.ip_suffix) }
    })
  ]
}

# Storage Infrastructure & Volume Patches
locals {
  # storage_attached_volumes matches data volumes named "<node prefix>-<ip suffix>-<name>" in sorted key order.
  storage_attached_volumes = {
    for name, spec in local.cluster_nodes : name => [
      for vol_key in sort(keys(var.storage_infrastructure_map)) : {
        pool           = var.storage_infrastructure_map[vol_key].pool_name
        volume         = var.storage_infrastructure_map[vol_key].volume_name
        os_disk_format = var.storage_infrastructure_map[vol_key].os_disk_format
      }
      if startswith(vol_key, "${var.cluster_identity.node_name_prefix}-${spec.ip_suffix}-")
    ]
  }

  # The user volume mounts at /var/mnt/<name>, on a formatted data disk or as a directory of the system disk.
  storage_volume_patches = var.volume_config == null ? [] : [
    var.volume_config.volume_type == "directory" ? yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UserVolumeConfig"
      name       = var.volume_config.name
      volumeType = "directory"
      }) : yamlencode(merge({
        apiVersion = "v1alpha1"
        kind       = "UserVolumeConfig"
        name       = var.volume_config.name
        provisioning = {
          diskSelector = { match = "disk.dev_path == '${var.volume_config.device}'" }
          minSize      = "1GiB"
        }
        }, var.volume_config.encryption == null ? {} : {
        encryption = {
          provider = var.volume_config.encryption.provider
          keys = [{
            slot        = 0
            lockToState = var.volume_config.encryption.lock_to_state
            tpm = {
              checkSecurebootStatusOnEnroll = var.talos_config.secureboot
            }
          }]
          options = ["no_read_workqueue", "no_write_workqueue"]
        }
    }))
  ]
}

# Machine Configuration & Manifests
locals {
  # overridePath preserves the pull-through cache project prefix on Talos 1.13+ mirror documents.
  config_registry_patches = var.registry_mirror_config == null ? [] : concat(
    [
      for domain, project in var.registry_mirror_config.mirrors : yamlencode({
        apiVersion = "v1alpha1"
        kind       = "RegistryMirrorConfig"
        name       = domain
        endpoints  = [{ url = "https://${var.registry_mirror_config.host}/v2/${project}", overridePath = true }]
      })
    ],
    [
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "RegistryTLSConfig"
        name       = var.registry_mirror_config.host
        ca         = var.registry_mirror_config.ca_pem
      })
    ]
  )

  # This patch delivers AuthenticationConfiguration under /var/lib because Talos 1.13+ lacks a native field.
  apiserver_authentication_config_path = "/var/lib/kube-apiserver-authentication-config.yaml"
  apiserver_authentication_patches = var.apiserver_config.authentication_config == null ? [] : [yamlencode({
    machine = {
      files = [{
        path        = local.apiserver_authentication_config_path
        permissions = 292 # 0o444
        op          = "create"
        content     = var.apiserver_config.authentication_config
      }]
    }
    cluster = {
      apiServer = {
        extraArgs = { "authentication-config" = local.apiserver_authentication_config_path }
        extraVolumes = [{
          hostPath  = local.apiserver_authentication_config_path
          mountPath = local.apiserver_authentication_config_path
          readonly  = true
        }]
      }
    }
  })]

  effective_bootstrap_config = var.bootstrap_config != null ? var.bootstrap_config : {
    iso_path             = var.talos_iso_path != null ? var.talos_iso_path : ""
    inline_manifests     = var.inline_manifests != null ? var.inline_manifests : {}
    platform_route_cidrs = var.platform_route_cidrs != null ? var.platform_route_cidrs : ["172.16.0.0/16"]
  }

  # config_inline_manifests places cilium first before remaining manifests in sorted key order.
  config_inline_manifests = concat(
    contains(keys(local.effective_bootstrap_config.inline_manifests), "cilium") ? [{ name = "cilium", contents = local.effective_bootstrap_config.inline_manifests["cilium"] }] : [],
    [for name in sort(keys(local.effective_bootstrap_config.inline_manifests)) : { name = name, contents = local.effective_bootstrap_config.inline_manifests[name] } if name != "cilium"]
  )
}

# Cluster VM Specification & Endpoint
locals {
  # cluster_endpoint binds the control plane endpoint to the catalog VIP elected by Talos Layer2VIPConfig.
  cluster_endpoint = "https://${local.network_primary.vip}:6443"

  cluster_vm_config = {
    storage_pool_name = module.talos_interface_planner.cluster_vm_config.storage_pool_name
    nodes = {
      for name, node in module.talos_interface_planner.cluster_vm_config.nodes : name => {
        vcpu                 = node.vcpu
        ram                  = node.ram
        os_disk_capacity_gib = node.os_disk_capacity_gib
        interfaces           = node.interfaces
        cpu_pin              = local.cluster_nodes[name].cpu_pin
        attached_volumes     = local.storage_attached_volumes[name]
      }
    }
  }
}

check "talos_iso_present" {
  assert {
    condition     = fileexists(local.effective_bootstrap_config.iso_path)
    error_message = "Talos ISO missing at ${local.effective_bootstrap_config.iso_path}. Build it via packer before applying this layer."
  }
}

check "node_count_matches_catalog" {
  assert {
    condition     = length(var.node_config) == length(local.network_primary.node_ips)
    error_message = "node_config MUST declare one node per address of the ip_range in the service catalog."
  }
}

check "data_disk_attached" {
  assert {
    condition     = var.volume_config == null || var.volume_config.volume_type != "disk" || alltrue([for name, volumes in local.storage_attached_volumes : length(volumes) > 0])
    error_message = "Every node requires one data volume from the foundation storage map, named <node prefix>-<ip suffix>-<name>."
  }
}
