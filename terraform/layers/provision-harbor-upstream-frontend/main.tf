
module "ansible_sync_oci" {
  count  = 1
  source = "../../modules/kvm-provisioning/configure/ansible-runner"

  depends_on = [
    vault_kv_secret_v2.robot_helm_creds,
    harbor_project.proxy_oci,
    harbor_project.proxy_projects,
    harbor_registry.proxy_registries,
    harbor_project.flux_projects,
    harbor_robot_account.flux_pusher,
    vault_kv_secret_v2.flux_pusher_creds,
  ]

  status_trigger = {
    runtime            = local.harbor_runtime.name
    node_ips           = local.harbor_node_ips
    harbor_release     = local.state.platform_harbor_upstream_addons.harbor_release
    defaults_sha256    = filesha256("${local.ansible_config.root_path}/collections/ansible_collections/csning1998/platform_foundation/roles/provision_harbor_upstream/defaults/main.yaml")
    flux_oci_artifacts = local.flux_oci_artifacts
  }
  ansible_config = merge(local.ansible_config, {
    playbook_paths = [
      "${local.ansible_config.root_path}/playbooks/playbook_provision.yaml"
    ]
  })
  inventory_data = local.inventory_data
  extra_vars     = local.ansible_extra_vars
}
