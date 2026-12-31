
locals {
  # Create a flat list of (database, extension) tuples for for_each
  db_extensions = flatten([
    for db_name, config in var.databases : [
      for ext in config.extensions : {
        database  = db_name
        extension = ext
      }
    ]
  ])
}

resource "postgresql_role" "users" {
  # Map keys are non-secret role names; nonsensitive() keeps for_each valid while var.users stays sensitive.
  for_each = toset(nonsensitive(keys(var.users)))

  name                = each.key
  password_wo         = var.users[each.key].password
  password_wo_version = nonsensitive(var.users[each.key].password_wo_version)
  login               = nonsensitive(var.users[each.key].login)
  superuser           = nonsensitive(var.users[each.key].superuser)
  create_database     = nonsensitive(var.users[each.key].create_database)
  roles               = nonsensitive(var.users[each.key].roles)
}

resource "postgresql_database" "dbs" {
  depends_on = [postgresql_role.users]

  for_each = var.databases

  name     = each.key
  owner    = each.value.owner
  encoding = each.value.encoding
}

resource "postgresql_extension" "extensions" {
  for_each = {
    for pair in local.db_extensions : "${pair.database}.${pair.extension}" => pair
  }

  name         = each.value.extension
  database     = postgresql_database.dbs[each.value.database].name
  drop_cascade = var.extension_drop_cascade
}
