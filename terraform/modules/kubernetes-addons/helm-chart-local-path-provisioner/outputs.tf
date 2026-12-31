
output "storage_class" {
  description = "StorageClass metadata served by the local-path provisioner."
  value = {
    name = var.storage_config.class_name
  }
  depends_on = [helm_release.local_path_provisioner]
}
