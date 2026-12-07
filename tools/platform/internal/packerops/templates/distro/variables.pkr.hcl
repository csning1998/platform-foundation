variable "build_name" {
  type        = string
  description = "The name of the build, derived from the image specification."
}

variable "vnc_port" {
  type        = number
  description = "VNC port for the build."
}

variable "output_directory" {
  type        = string
  description = "Absolute output directory for the built qcow2 artifact."
}

variable "playbook_file" {
  type        = string
  description = "Absolute path to the Ansible playbook."
}

variable "ansible_dir" {
  type        = string
  description = "Absolute path to the Ansible inventory directory."
}

variable "ansible_config" {
  type        = string
  description = "Absolute path to ansible.cfg."
}

variable "common_spec" {
  type = object({
    cpus      = number
    memory    = number
    disk_size = number
  })
  description = "Defines common hardware parameters shareable across any OS."
}

variable "os_spec" {
  type = object({
    distro       = string
    version      = string
    iso_url      = string
    iso_checksum = string
  })
  description = "Defines OS-specific metadata (ISO, distro, version)."
}

variable "net_bridge" {
  type    = string
  default = "virbr0"
}

variable "net_device" {
  type    = string
  default = "virtio-net"
}

variable "ssh_username" {
  description = "Login name of the guest VM."
  type        = string
}

variable "ssh_password" {
  description = "Password of the guest VM login."
  type        = string
  sensitive   = true
}

variable "ssh_password_hash" {
  description = "Crypt hash of the guest VM password for the autoinstall identity."
  type        = string
  sensitive   = true
}

variable "ssh_public_key_path" {
  description = "Path of the public key which the image authorizes for the guest VM login."
  type        = string
}
