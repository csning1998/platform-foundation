output "inventory" {
  description = "Generated Ansible inventory YAML content and written file path."
  value = {
    content   = local_file.inventory.content
    file_path = local_file.inventory.filename
  }
}
