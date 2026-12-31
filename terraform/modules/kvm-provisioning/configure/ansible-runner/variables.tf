
variable "ansible_config" {
  description = "Ansible execution paths, playbook selection, tags, and connection settings."
  type = object({
    root_path         = string
    inventory_file    = string
    playbook_paths    = list(string)
    identity_key_path = optional(string)
    known_hosts_path  = optional(string)
    verbosity         = optional(number, 4)
    tags              = optional(list(string), [])
    skip_tags         = optional(list(string), [])
  })

  validation {
    condition     = var.ansible_config.root_path != ""
    error_message = "root_path must be a non-empty string."
  }

  validation {
    condition     = length(var.ansible_config.playbook_paths) > 0
    error_message = "ansible_config.playbook_paths must contain at least one path."
  }
}

# Dynamic Ansible inventory YAML schema varies per consuming role.
variable "inventory_data" {
  description = "Structured inventory data object passed to yamlencode."
  type        = any
}

variable "extra_vars" {
  description = "Map of sensitive/extra variables to pass to Ansible CLI (-e)."
  type        = map(string)
  default     = {}
  sensitive   = true
}

# Arbitrary trigger payload hashed into the inventory comment to re-run playbooks on drift.
variable "status_trigger" {
  description = "Arbitrary value whose modification triggers re-execution of the provisioner."
  type        = any
}
