
# Embeds Cilium only so talos_cluster_health guarantees apiserver:6443 and node Ready before addons run.
module "helm_chart_cilium" {
  source = "../../modules/kubernetes-addons/helm-chart-cilium"

  helm_config = {
    chart_repository   = local.spire_child_chart_repository.cilium
    version            = var.helm_chart_version.cilium
    kubernetes_version = var.talos_config.kubernetes_version
  }
  cilium_config = {
    kubeprism_port = var.talos_config.kubeprism_port
    node_count     = length(var.node_config)
    mtu            = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.global_mtu
  }
}

module "establish_platform_spire_child_talos_cluster" {
  source = "../../modules/kvm-provisioning/orchestrate/linux-talos-cluster"

  cluster_identity           = local.spire_child_cluster_identity
  cluster_network_map        = { (local.spire_child_cluster_name) = local.spire_child_cluster_network }
  network_infrastructure_map = { (local.spire_child_cluster_name) = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.spire_child_cluster_name].network }
  bootstrap_config = {
    iso_path         = "${local.state.foundation_libvirt_resources.foundation_paths.packer_output}/talos-${trimprefix(var.talos_config.talos_version, "v")}/metal-amd64.iso"
    inline_manifests = module.helm_chart_cilium.inline_manifests
  }
  talos_config     = merge(var.talos_config, { skip_kubernetes_checks = false })
  node_config      = var.node_config
  apiserver_config = { authentication_config = local.kube_apiserver_authentication_config }
  volume_config    = { name = "spire-server", volume_type = "directory" } # to preserve data after reboot
}

# This module publishes kubeconfig and TLS client credentials to Downstream KV for downstream consumers.
module "credential_spire_child" {
  source    = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version   = "0.1.3"
  providers = { vault = vault.downstream }

  vault_credential_context = {
    kv_path = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["spire"]["child"].cluster_config
    static = {
      talos_ca_certificate_b64     = module.establish_platform_spire_child_talos_cluster.credentials.client_configuration.ca_certificate
      talos_client_certificate_b64 = module.establish_platform_spire_child_talos_cluster.credentials.client_configuration.client_certificate
      talos_client_key_b64         = module.establish_platform_spire_child_talos_cluster.credentials.client_configuration.client_key
      content_b64                  = base64encode(module.establish_platform_spire_child_talos_cluster.credentials.kubeconfig_raw)
    }
  }
}
