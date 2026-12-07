locals {
  ssh_username      = var.ssh_username
  ssh_password      = var.ssh_password
  ssh_password_hash = var.ssh_password_hash

  final_hostname = var.build_name
  final_vm_name  = "${var.os_spec.distro}-${var.os_spec.version}-${var.build_name}.qcow2"

  source_checksum = var.source_image_checksum != "none" ? var.source_image_checksum : (
    fileexists("${var.source_image}.sha256") ? "sha256:${split(" ", file("${var.source_image}.sha256"))[0]}" : "none"
  )
}

source "qemu" "ubuntu" {
  vm_name          = local.final_vm_name
  output_directory = var.output_directory
  vnc_port_min     = var.vnc_port
  vnc_port_max     = var.vnc_port

  cpus      = var.common_spec.cpus
  memory    = var.common_spec.memory
  disk_size = var.common_spec.disk_size

  iso_url      = var.source_image
  iso_checksum = local.source_checksum
  disk_image   = true

  disk_interface = "virtio"
  net_bridge     = var.net_bridge
  net_device     = var.net_device
  accelerator    = "kvm"
  qemu_binary    = "/usr/bin/qemu-system-x86_64"
  qemuargs       = [["-cpu", "host"]]
  headless       = true
  format         = "qcow2"

  cd_content = {
    "/user-data" = templatefile("${path.root}/http/user-data", {
      hostname      = local.final_hostname
      username      = local.ssh_username
      password_hash = local.ssh_password_hash
    })
    "/meta-data" = "instance-id: ${local.final_hostname}\nlocal-hostname: ${local.final_hostname}"
  }
  cd_label = "cidata"

  boot_wait = "5s"

  ssh_username     = local.ssh_username
  ssh_password     = local.ssh_password
  ssh_timeout      = "10m"
  shutdown_command = "sudo shutdown -P now"
}
