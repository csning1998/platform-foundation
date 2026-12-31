variables {
  node_config = {
    "00" = {
      ip_suffix            = 200
      vcpu                 = 2
      ram                  = 2048
      os_disk_capacity_gib = 40
      extra_networks       = {}
    }
  }

  planner_config = {
    storage_pool_name     = "example-pool"
    service_segment_names = []
  }

  cluster_network = {
    mac_address = "52:54:00:00:aa:10"
    cidr_block  = "192.0.20.0/24"
  }

  network_infra = {
    nat = {
      name        = "example-cluster-nat"
      bridge_name = "virbr-ex-n"
      gateway     = "192.0.10.1"
      prefix      = 24
      mtu         = 1450
    }
    hostonly = {
      name        = "example-target-segment"
      bridge_name = "virbr-ex-h"
      gateway     = "192.0.20.1"
      prefix      = 24
      mtu         = 1450
    }
  }

  cluster_network_map = {
    "example-target-segment" = {
      interface_alias = "v_example_tgt01"
      mac_address     = "52:54:00:00:aa:10"
      cidr_block      = "192.0.20.0/24"
    }
  }
}

run "nat_and_hostonly_macs_remain_distinct_when_byte_three_is_zero" {
  command = plan

  assert {
    condition     = output.cluster_vm_config.nodes["00"].interfaces[0].mac == "52:54:00:01:aa:10"
    error_message = "NAT interface MAC must flip byte three to 01 when the hostonly MAC carries 00."
  }

  assert {
    condition     = output.cluster_vm_config.nodes["00"].interfaces[1].mac == "52:54:00:00:aa:10"
    error_message = "Hostonly interface MAC must preserve the cluster segment MAC address."
  }

  assert {
    condition     = output.cluster_vm_config.nodes["00"].interfaces[0].mac != output.cluster_vm_config.nodes["00"].interfaces[1].mac
    error_message = "NAT and hostonly interfaces on the same node must not share a MAC address."
  }
}

run "service_segment_mac_does_not_collide_with_segment_owner_hostonly_mac" {
  command = plan

  variables {
    node_config = {
      "00" = {
        ip_suffix            = 10
        vcpu                 = 2
        ram                  = 2048
        os_disk_capacity_gib = 40
        extra_networks = {
          "example-bastion-net" = "192.0.99.10/24"
        }
      }
      "01" = {
        ip_suffix            = 11
        vcpu                 = 2
        ram                  = 2048
        os_disk_capacity_gib = 40
        extra_networks = {
          "example-bastion-net" = "192.0.99.11/24"
        }
      }
    }

    planner_config = {
      storage_pool_name     = "example-pool"
      service_segment_names = ["example-target-segment"]
    }

    cluster_network = {
      mac_address = "52:54:00:8b:17:45"
      cidr_block  = "192.0.30.0/24"
    }

    network_infra = {
      nat = {
        name        = "example-peer-nat"
        bridge_name = "virbr-peer-n"
        gateway     = "192.0.31.1"
        prefix      = 24
        mtu         = 1450
      }
      hostonly = {
        name        = "example-peer-segment"
        bridge_name = "virbr-peer-h"
        gateway     = "192.0.30.1"
        prefix      = 24
        mtu         = 1450
      }
    }
  }

  assert {
    condition     = output.cluster_vm_config.nodes["00"].interfaces[2].network_name == "example-target-segment"
    error_message = "Index 2 must hold the attached service segment interface."
  }

  assert {
    condition     = output.cluster_vm_config.nodes["00"].interfaces[2].mac != "52:54:00:00:aa:10"
    error_message = "Peer service segment MAC on node 00 must not collide with the segment owner hostonly MAC."
  }

  assert {
    condition     = output.cluster_vm_config.nodes["01"].interfaces[2].mac != "52:54:00:00:aa:11"
    error_message = "Peer service segment MAC on node 01 must not collide with the segment owner second node hostonly MAC."
  }

  assert {
    condition     = length(distinct([for n in ["00", "01"] : output.cluster_vm_config.nodes[n].interfaces[2].mac])) == 2
    error_message = "Peer service segment MACs across nodes 00 and 01 must be distinct."
  }

  assert {
    condition     = length(distinct(flatten([for n in ["00", "01"] : [for iface in output.cluster_vm_config.nodes[n].interfaces : iface.mac]]))) == 8
    error_message = "Every interface across both peer nodes must carry a distinct MAC address."
  }
}
