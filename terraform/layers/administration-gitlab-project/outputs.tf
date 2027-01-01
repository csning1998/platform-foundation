
output "gitlab_project_id" {
  description = "Numeric identifier of the GitLab project of this repository."
  value       = module.provisioner_gitlab_project.project_id
}

output "project_id" {
  description = "Deprecated transitional alias of gitlab_project_id retained until all downstream consumers migrate."
  value       = module.provisioner_gitlab_project.project_id
}
