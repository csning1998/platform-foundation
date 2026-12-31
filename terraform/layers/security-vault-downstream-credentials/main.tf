
module "credential_keycloak_frontend" {
  source  = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version = "0.1.3"

  providers = {
    vault = vault.downstream
  }

  vault_credential_context = {
    kv_path = local.downstream_kv_paths["keycloak"]["frontend"].app
    static = {
      keycloak_admin_user = var.keycloak_bootstrap_users.admin_user
      keycloak_db_user    = var.keycloak_bootstrap_users.db_user
    }
    generate = {
      keycloak_admin_password = { length = 32 }
      keycloak_db_password    = { length = 32 }
    }
  }
}

module "credential_harbor_upstream_frontend" {
  source  = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version = "0.1.3"

  providers = {
    vault = vault.downstream
  }

  vault_credential_context = {
    kv_path = local.downstream_kv_paths["harbor-upstream"]["frontend"].app
    generate = {
      harbor_upstream_admin_password = { length = 32 }
      harbor_upstream_pg_db_password = { length = 32 }
      harbor_upstream_secret_key     = { length = 16 }
    }
  }
}

# The Hubble UI login. External Secrets Operator derives the bcrypt htpasswd line inside the cluster. No hash enters a Terraform state.
module "credential_cilium_hubble_ui" {
  source  = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version = "0.1.3"

  providers = {
    vault = vault.downstream
  }

  vault_credential_context = {
    kv_path = local.kv_path_cilium_hubble_ui
    generate = {
      password      = { length = 24 }
      cookie_secret = { length = 32 }
    }
  }
}

module "credential_keycloak_oidc_users" {
  source  = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version = "0.1.3"

  providers = {
    vault = vault.downstream
  }

  vault_credential_context = {
    kv_path = "${local.foundation_owner_code}/keycloak/frontend/oidc-users"
    generate = {
      for key in var.keycloak_oidc_user_ids : key => { length = 24 }
    }
  }
}
