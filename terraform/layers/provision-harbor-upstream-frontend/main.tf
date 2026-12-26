
module "ansible_sync_oci" {
  source = "../../modules/kvm-provisioning/configure/ansible-runner"

  depends_on = [
    vault_kv_secret_v2.robot_helm_creds,
    harbor_project.proxy_oci,
    harbor_project.proxy_projects,
    harbor_registry.proxy_registries
  ]

  status_trigger = local.state.platform_harbor_upstream_frontend.generic_cluster.topology_node
  ansible_config = local.ansible_config
  inventory_data = local.inventory_data
  extra_vars     = local.ansible_extra_vars
  playbook_paths = [
    "${local.ansible_config.root_path}/playbooks/playbook_provision.yaml"
  ]
}
