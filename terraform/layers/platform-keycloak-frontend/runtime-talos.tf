
# Talos runtime resources gated by is_runtime_talos.
resource "terraform_data" "talos_inputs_validation" {
  count = local.is_runtime_talos ? 1 : 0
  input = local.keycloak_cluster_runtime

  lifecycle {
    precondition {
      condition     = var.talos_config != null && var.helm_chart_version != null && length(local.talos_nodes) > 0
      error_message = "The Talos runtime of keycloak requires talos_config, helm_chart_version, and service_config[*].nodes."
    }
  }
}

# This module references the leaf role owned by security-vault-downstream-pki.
module "vault_auth_keycloak_talos" {
  count     = local.is_runtime_talos ? 1 : 0
  source    = "../../modules/vault-provisioning/vault-generic-kubernetes-auth"
  providers = { vault = vault.downstream }

  cluster_name = local.keycloak_cluster_name
  pki_config = {
    mount_path         = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.path
    role_name          = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.leaf_roles["keycloak-frontend"].name
    issuer_policy_name = local.terraform_operator.cluster_issuer_policy
  }
  external_secrets_config = {
    kv_paths    = [local.downstream_kv_paths["keycloak"]["frontend"].app]
    policy_name = local.terraform_operator.external_secrets_policy
  }
}

module "helm_chart_cilium" {
  count  = local.is_runtime_talos ? 1 : 0
  source = "../../modules/kubernetes-addons/helm-chart-cilium"

  helm_config = {
    chart_repository   = local.harbor_registry_mirror.chart_repository
    version            = var.helm_chart_version.cilium
    kubernetes_version = var.talos_config.kubernetes_version
  }
  cilium_config = {
    kubeprism_port = var.talos_config.kubeprism_port
    node_count     = length(local.talos_nodes)
    mtu            = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.global_mtu
    gateway_api    = var.talos_config.gateway_api
  }
}

# Talos embeds only Cilium inline; platform-keycloak-frontend-operators installs cert-manager, External Secrets, and Flux2 via helm_release.
module "establish_platform_keycloak_talos_cluster" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kvm-provisioning/orchestrate/linux-talos-cluster"
  depends_on = [terraform_data.talos_inputs_validation]

  cluster_identity           = module.terraform_layer_context.primary.identity
  cluster_network_map        = { (local.keycloak_cluster_name) = module.terraform_layer_context.primary.network }
  network_infrastructure_map = { (local.keycloak_cluster_name) = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.keycloak_cluster_name].network }
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure
  bootstrap_config = {
    iso_path         = "${local.state.foundation_libvirt_resources.foundation_paths.packer_output}/talos-${trimprefix(var.talos_config.talos_version, "v")}/metal-amd64.iso"
    inline_manifests = module.helm_chart_cilium[0].inline_manifests
  }
  talos_config  = var.talos_config
  node_config   = local.talos_nodes
  volume_config = local.talos_volume

  registry_mirror_config = {
    host    = local.harbor_registry_mirror.host
    ca_pem  = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
    mirrors = local.harbor_registry_mirror.mirrors
  }
}

# This module stores Talos credentials and kubeconfig in Downstream Vault with this cluster's lifecycle.
module "credential_keycloak_talos" {
  count     = local.is_runtime_talos ? 1 : 0
  source    = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version   = "0.1.3"
  providers = { vault = vault.downstream }

  vault_credential_context = {
    kv_path = local.state.foundation_libvirt_resources.foundation_vault_path.kv_paths["keycloak"]["frontend"].cluster_config
    static = {
      talos_ca_certificate_b64     = module.establish_platform_keycloak_talos_cluster[0].credentials.client_configuration.ca_certificate
      talos_client_certificate_b64 = module.establish_platform_keycloak_talos_cluster[0].credentials.client_configuration.client_certificate
      talos_client_key_b64         = module.establish_platform_keycloak_talos_cluster[0].credentials.client_configuration.client_key
      content_b64                  = base64encode(module.establish_platform_keycloak_talos_cluster[0].credentials.kubeconfig_raw)
    }
  }
}
