output "inventory" {
  description = "Generated Ansible inventory YAML content and written file path."
  value = {
    content   = local_file.inventory.content
    file_path = local_file.inventory.filename
  }
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
output "inventory_content" {
  description = "Deprecated flat inventory YAML content superseded by inventory.content."
  value       = local_file.inventory.content
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
output "inventory_file_path" {
  description = "Deprecated flat inventory file path superseded by inventory.file_path."
  value       = local_file.inventory.filename
}
