# Talos runtime resources gated by is_runtime_talos.
locals {
  # Upstream OCI registries avoid circular dependencies before Harbor Upstream serves as a mirror.
  harbor_upstream_chart_repository = {
    cilium = "oci://quay.io/cilium/charts"
  }

  harbor_primary_role_candidates = [for role, cfg in var.service_config : role if cfg.primary]
  harbor_primary_role            = length(local.harbor_primary_role_candidates) > 0 ? local.harbor_primary_role_candidates[0] : one(keys(var.service_config))
  harbor_cluster_name            = module.terraform_layer_context.primary.identity.cluster_name

  talos_nodes = {
    for key, node in var.service_config[local.harbor_primary_role].nodes : key => {
      ip_suffix      = node.ip_suffix
      vcpu           = node.vcpu
      ram            = node.ram_size
      extra_networks = merge(node.extra_networks, lookup(local.bastion_network_nodes, key, {}))
    }
  }
  talos_volume       = var.service_config[local.harbor_primary_role].volume
  talos_inputs_ready = local.is_runtime_talos && var.talos_config != null && var.helm_chart_version != null && var.helm_chart_version.cilium != null && length(local.talos_nodes) > 0
}

resource "terraform_data" "talos_inputs_validation" {
  count = local.is_runtime_talos ? 1 : 0
  input = local.harbor_runtime

  lifecycle {
    precondition {
      condition     = var.talos_config != null && var.helm_chart_version != null && var.helm_chart_version.cilium != null && length(local.talos_nodes) > 0
      error_message = "The Talos runtime of harbor-upstream requires talos_config, helm_chart_version, and service_config[*].nodes."
    }
  }
}

module "helm_chart_cilium" {
  count  = local.talos_inputs_ready ? 1 : 0
  source = "../../modules/kubernetes-addons/helm-chart-cilium"

  helm_config = {
    chart_repository   = local.harbor_upstream_chart_repository.cilium
    version            = var.helm_chart_version.cilium
    kubernetes_version = var.talos_config.kubernetes_version
  }
  cilium_config = {
    kubeprism_port = var.talos_config.kubeprism_port
    node_count     = length(local.talos_nodes)
    mtu            = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.global_mtu
  }
}

# Talos applies only Cilium inline; platform-harbor-upstream-operators installs cert-manager and External Secrets via helm_release.
module "establish_platform_harbor_upstream_talos_cluster" {
  count      = local.talos_inputs_ready ? 1 : 0
  source     = "../../modules/kvm-provisioning/orchestrate/linux-talos-cluster"
  depends_on = [terraform_data.talos_inputs_validation]

  cluster_identity           = module.terraform_layer_context.primary.identity
  cluster_network_map        = { (local.harbor_cluster_name) = module.terraform_layer_context.primary.network }
  network_infrastructure_map = { (local.harbor_cluster_name) = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.harbor_cluster_name].network }
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure
  bootstrap_config = {
    iso_path         = "${local.state.foundation_libvirt_resources.foundation_paths.packer_output}/talos-${trimprefix(var.talos_config.talos_version, "v")}/metal-amd64.iso"
    inline_manifests = module.helm_chart_cilium[0].inline_manifests
  }
  talos_config  = var.talos_config
  node_config   = local.talos_nodes
  volume_config = local.talos_volume
}

# Stores Talos credentials and kubeconfig in Downstream Vault for platform-harbor-upstream-addons.
module "credential_harbor_upstream_talos" {
  count     = local.talos_inputs_ready ? 1 : 0
  source    = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version   = "0.1.3"
  providers = { vault = vault.downstream }

  vault_credential_context = {
    kv_path = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].cluster_config
    static = {
      talos_ca_certificate_b64     = module.establish_platform_harbor_upstream_talos_cluster[0].credentials.client_configuration.ca_certificate
      talos_client_certificate_b64 = module.establish_platform_harbor_upstream_talos_cluster[0].credentials.client_configuration.client_certificate
      talos_client_key_b64         = module.establish_platform_harbor_upstream_talos_cluster[0].credentials.client_configuration.client_key
      content_b64                  = base64encode(module.establish_platform_harbor_upstream_talos_cluster[0].credentials.kubeconfig_raw)
    }
  }
}
