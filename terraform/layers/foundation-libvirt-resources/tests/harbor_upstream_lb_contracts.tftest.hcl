mock_provider "vault" {}
mock_provider "libvirt" {}

override_data {
  target = data.vault_generic_secret.registry_platform_network_allocation
  values = {
    data = {
      domain_suffix        = "homelab-infra.dev"
      bastion_publish_cidr = "172.16.0.0/24"
      stage_domains        = "[\"production.homelab-infra.dev\"]"
      network_cidr         = "172.16.0.0/16"
      pod_network_cidr     = "10.64.0.0/10"
      service_network_cidr = "10.128.0.0/10"
      network_baseline = jsonencode({
        global_mac_prefix  = "52:54:00"
        global_mtu         = 1450
        global_mss         = 1360
        host_vip_offset    = 250
        node_exporter_port = 9100
        cidr_subnet_bits   = 8
        cidr_nat_offset    = 124
        cidr_index_max     = 248
      })
    }
  }
}

run "harbor_upstream_avoids_cilium_l2_bootstrap_deadlock" {
  command = plan

  assert {
    condition     = contains(var.service_catalog["harbor-upstream"].components["frontend"].tags, "self-managed-lb")
    error_message = "harbor-upstream frontend must carry self-managed-lb to avoid circular bootstrap dependency with provision-cilium-hubble L2 VIP announcements."
  }
}
