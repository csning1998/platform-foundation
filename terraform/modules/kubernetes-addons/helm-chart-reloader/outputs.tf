
output "release" {
  description = "Structured metadata for the Reloader Helm release. Null when reloader_config.enabled is false."
  value = var.reloader_config.enabled ? {
    name      = helm_release.reloader[0].name
    namespace = helm_release.reloader[0].namespace
    version   = helm_release.reloader[0].version
  } : null
}
