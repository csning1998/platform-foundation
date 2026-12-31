
resource "libvirt_network" "nat_networks" {
  for_each = local.domain_config.create_networks ? var.network_infrastructure : {}

  name      = each.value.nat.name
  autostart = true
  bridge    = { name = each.value.nat.bridge_name }
  forward   = { mode = "nat" }

  ips = [{
    address = each.value.nat.gateway
    prefix  = each.value.nat.prefix
    dhcp = {
      ranges = each.value.nat.dhcp != null ? [{
        start = each.value.nat.dhcp.start
        end   = each.value.nat.dhcp.end
      }] : []
    }
  }]
}

resource "libvirt_network" "hostonly_networks" {
  for_each = local.domain_config.create_networks ? var.network_infrastructure : {}

  name      = each.value.hostonly.name
  autostart = true
  bridge    = { name = each.value.hostonly.bridge_name }
  forward   = { mode = "route" }

  ips = [{
    address = each.value.hostonly.gateway
    prefix  = each.value.hostonly.prefix
  }]
}

resource "libvirt_network" "service_networks" {
  for_each = local.domain_config.create_networks ? { for seg in var.talos_cluster_service_segments : seg.name => seg } : {}

  name      = each.value.name
  autostart = true
  bridge    = { name = each.value.bridge_name }
  forward   = { mode = "route" }

  ips = [{
    address = cidrhost(each.value.cidr, 1)
    prefix  = tonumber(split("/", each.value.cidr)[1])
  }]
}

# Read-only boot media attached across boots while Talos installs over network machine configuration.
resource "libvirt_volume" "talos_iso" {
  name = "talos-metal-amd64-${basename(dirname(local.domain_config.talos_iso_path))}.iso"
  pool = var.talos_cluster_vm_config.storage_pool_name

  target = {
    format = {
      type = "iso"
    }
  }

  create = {
    content = {
      url = abspath(local.domain_config.talos_iso_path)
    }
  }
}

# Empty target disk partitioned by Talos upon receiving machine configuration without cloud-init.
resource "libvirt_volume" "os_disk" {
  for_each = var.talos_cluster_vm_config.nodes

  pool     = var.talos_cluster_vm_config.storage_pool_name
  name     = "${each.key}-os.${local.domain_config.os_disk_format}"
  capacity = each.value.os_disk_capacity_gib * 1024 * 1024 * 1024

  target = {
    format = {
      type = local.domain_config.os_disk_format
    }
  }
}

resource "terraform_data" "node_trust_config" {
  input = var.node_trust_config
}

resource "libvirt_domain" "nodes" {
  depends_on = [
    libvirt_network.service_networks,
    libvirt_network.nat_networks,
    libvirt_network.hostonly_networks,
  ]

  for_each = var.talos_cluster_vm_config.nodes

  name        = each.key
  type        = "kvm"
  vcpu        = each.value.vcpu
  memory      = each.value.ram
  memory_unit = "MiB"
  autostart   = false
  running     = true

  os = {
    type         = "hvm"
    arch         = "x86_64"
    type_machine = var.node_trust_config.enable_secure_boot ? "q35" : null
    firmware     = var.node_trust_config.enable_secure_boot ? "efi" : null
    firmware_info = var.node_trust_config.enable_secure_boot ? {
      features = [
        { name = "secure-boot", enabled = "yes" },
        { name = "enrolled-keys", enabled = "no" },
      ]
    } : null
  }
  features = var.node_trust_config.enable_secure_boot ? {
    acpi = true
    apic = {}
    smm  = { state = "on" }
  } : null
  cpu = { mode = "host-passthrough" }

  # CPU pinning requires explicit caller CPU sets because per-cluster pinning cannot see sibling clusters.
  cpu_tune = each.value.cpu_pin == null ? null : {
    vcpu_pin = [for i, cpu in each.value.cpu_pin : { vcpu = i, cpu_set = tostring(cpu) }]
  }

  devices = {
    disks = concat([
      # Unpartitioned vda falls through to ISO boot order 2 before Talos installation completes.
      {
        device = "disk"
        target = { dev = "vda", bus = "virtio" }
        driver = { type = local.domain_config.os_disk_format }
        boot   = { order = 1 }
        source = {
          volume = {
            pool   = var.talos_cluster_vm_config.storage_pool_name
            volume = libvirt_volume.os_disk[each.key].name
          }
        }
      },
      # talos.halt_if_installed prevents ISO re-installation on subsequent reboots.
      {
        device = "cdrom"
        target = { dev = "sda", bus = "sata" }
        boot   = { order = 2 }
        source = {
          volume = {
            pool   = var.talos_cluster_vm_config.storage_pool_name
            volume = libvirt_volume.talos_iso.name
          }
        }
      }
      ],
      # Attaches data disks sequentially starting at vdb.
      [
        for idx, vol in each.value.attached_volumes : {
          device = "disk"
          target = { dev = "vd${substr("bcdefghijklmnopqrstuvwxyz", idx, 1)}", bus = "virtio" }
          driver = { type = vol.os_disk_format }
          source = {
            volume = {
              pool   = vol.pool
              volume = vol.volume
            }
          }
        }
    ])

    interfaces = [
      for idx, iface in each.value.interfaces : {
        type        = "network"
        mac         = { address = iface.mac }
        model       = { type = "virtio" }
        source      = { network = { network = iface.network_name } }
        wait_for_ip = idx == 0 ? { timeout = 300, source = "lease" } : null
        # wait_for_ip monitors DHCP lease readiness on the primary NAT interface only.
      }
    ]

    consoles = [
      {
        type   = "pty"
        target = { port = 0, type = "serial" }
      },
      {
        type   = "pty"
        target = { port = 1, type = "virtio" }
      }
    ]

    # VNC binds to loopback to require SSH tunneling through the hypervisor.
    graphics = [{
      vnc = { listen = "127.0.0.1", autoport = "yes" }
    }]

    videos = [{
      model = {
        type    = "vga"
        vram    = 16384
        primary = "yes"
        heads   = 1
      }
    }]

    tpms = var.node_trust_config.enable_vtpm ? [{
      model = "tpm-crb"
      backend = {
        emulator = merge(
          {
            version          = "2.0"
            persistent_state = "yes"
          },
          var.node_trust_config.swtpm_secret_uuid == null ? {} : {
            encryption = {
              secret = var.node_trust_config.swtpm_secret_uuid
            }
          }
        )
      }
    }] : null
  }

  # lifecycle ignores device drift caused by libvirt recomputing XML attributes after initial bootstrap.
  lifecycle {
    ignore_changes = [devices]
    replace_triggered_by = [
      libvirt_volume.os_disk[each.key],
      terraform_data.node_trust_config,
    ]
  }
}
