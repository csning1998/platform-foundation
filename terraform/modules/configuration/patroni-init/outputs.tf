
output "databases" {
  description = "Created databases information"
  value       = postgresql_database.dbs
}

output "users" {
  description = "Created users non-credential metadata."
  value = {
    for k, v in postgresql_role.users : k => {
      name            = v.name
      login           = v.login
      superuser       = v.superuser
      create_database = v.create_database
      roles           = v.roles
    }
  }
}

output "extensions" {
  description = "Created extensions information"
  value       = postgresql_extension.extensions
}
