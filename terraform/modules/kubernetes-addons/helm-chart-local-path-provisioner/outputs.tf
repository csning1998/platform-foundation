
output "storage_class" {
  description = "StorageClass metadata served by the local-path provisioner."
  value = {
    name = var.storage_config.class_name
  }
  depends_on = [helm_release.local_path_provisioner]
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
output "storage_class_name" {
  description = "Deprecated flat StorageClass name superseded by storage_class.name."
  value       = var.storage_config.class_name
  depends_on  = [helm_release.local_path_provisioner]
}
