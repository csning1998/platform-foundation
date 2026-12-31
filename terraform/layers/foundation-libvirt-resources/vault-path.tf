
# Each leaf designates a single writer layer to keep KV writes isolated per component path.
locals {
  foundation_owner_code = var.foundation_identity.owner_code

  kv_leaf = {
    ssh             = "ssh"
    cluster_config  = "cluster-config"
    app             = "app"
    addon           = "addon" # Prefix completed by consumers as addon-<name>.
    init            = "init"
    join_token      = "join-token"
    registrar       = "registrar"
    parent_attestor = "parent-attestor"
    robot           = "robot"
  }

  foundation_kv_paths = {
    for s_name, components in module.foundation_libvirt_resources.vault_path.credential_paths : s_name => {
      for c_name, base in components : c_name => {
        for key, leaf in local.kv_leaf : key => "${base}/${leaf}"
      }
    }
  }

  addon_leaves = {
    hubble_ui = {
      service   = "cilium"
      component = "hubble"
      name      = "hubble-ui"
    }
  }

  foundation_addon_paths = {
    for key, item in local.addon_leaves : key =>
    "${module.foundation_libvirt_resources.vault_path.credential_paths[item.service][item.component]}/${local.kv_leaf.addon}/${item.name}"
  }

  oidc_client_base_path = "${module.foundation_libvirt_resources.vault_path.credential_paths["keycloak"]["frontend"]}/oidc-client"

  oidc_client_names = {
    harbor_upstream_frontend = "harbor-upstream-frontend"
    vault_frontend           = "vault-frontend"
  }

  foundation_oidc_client_paths = {
    for key, name in local.oidc_client_names : key => "${local.oidc_client_base_path}/${name}"
  }
}
