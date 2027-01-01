
# This module owns the cluster PKI role to include chart-derived Hubble TLS SANs.
module "vault_auth_cilium_hubble" {
  source    = "../../modules/vault-provisioning/vault-generic-kubernetes-auth"
  providers = { vault = vault.downstream }

  cluster_name = local.cilium_hubble_cluster_name
  pki_config = {
    mount_path           = local.state.security_vault_downstream_pki.vault_downstream_pki_configuration.path
    role_allowed_domains = concat(local.cilium_hubble_cluster_pki.dns_san, module.helm_chart_cilium.hubble_tls.domains)
    role_ou              = local.cilium_hubble_cluster_pki.ou
    issuer_policy_name   = local.terraform_operator.cluster_issuer_policy
  }
  external_secrets_config = {
    kv_paths    = [local.state.foundation_libvirt_resources.foundation_vault_path.addon_paths.hubble_ui]
    policy_name = local.terraform_operator.external_secrets_policy
  }
  secondary_issuer_config = {
    cluster_issuer_name  = "platform-mesh-issuer"
    service_account_name = "platform-mesh-issuer"
    namespace            = "cert-manager"
    auth_role_name       = "${local.cilium_hubble_cluster_name}-mesh"
    pki_mount_path       = local.state.security_vault_downstream_pki.mesh_pki.mount_path
    pki_role_name        = local.state.security_vault_downstream_pki.mesh_pki.role_names[local.cilium_hubble_cluster_name]
    issuer_policy_name   = local.terraform_operator.mesh_cluster_issuer_policy
  }
}

module "helm_chart_cilium" {
  source = "../../modules/kubernetes-addons/helm-chart-cilium"

  helm_config = {
    chart_repository   = local.harbor_registry_mirror.chart_repository
    version            = var.helm_chart_version.cilium
    kubernetes_version = var.talos_config.kubernetes_version
  }
  cilium_config = {
    kubeprism_port = var.talos_config.kubeprism_port
    node_count     = length(var.node_config)
    mtu            = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.global_mtu
    cluster_name   = local.cilium_mesh_cluster_name
    cluster_id     = 1
    gateway_api    = var.talos_config.gateway_api
  }
  hubble_config    = { enabled = true }
  telemetry_config = { enabled = true }
  clustermesh_config = {
    enabled       = true
    apiserver_vip = local.clustermesh_apiserver_vip
    issuer_name   = module.vault_auth_cilium_hubble.secondary_issuer.name
    mesh_ca_pem   = local.state.security_vault_downstream_pki.mesh_pki.ca_cert_pem
  }
}

# Talos embeds only Cilium inline; platform-cilium-hubble-operators installs cert-manager, External Secrets, and Flux2 via helm_release.
module "establish_platform_cilium_hubble_talos_cluster" {
  source = "../../modules/kvm-provisioning/orchestrate/linux-talos-cluster"

  cluster_identity           = local.cilium_hubble_cluster_identity
  cluster_network_map        = local.network_map
  network_infrastructure_map = { (local.cilium_hubble_cluster_name) = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.cilium_hubble_cluster_name].network }
  network_service_segments   = local.network_service_segments
  bootstrap_config = {
    iso_path         = "${local.state.foundation_libvirt_resources.foundation_paths.packer_output}/talos-${trimprefix(var.talos_config.talos_version, "v")}/metal-amd64.iso"
    inline_manifests = module.helm_chart_cilium.inline_manifests
  }
  talos_config = var.talos_config

  registry_mirror_config = {
    host    = local.harbor_registry_mirror.host
    ca_pem  = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
    mirrors = local.harbor_registry_mirror.mirrors
  }

  node_config = {
    for key, spec in var.node_config : key => merge(spec, {
      extra_networks = local.bastion_network_nodes[key]
    })
  }
}

# This module stores kubeconfig in Downstream Vault to track this cluster's lifecycle.
module "credential_cilium_hubble" {
  source    = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version   = "0.1.3"
  providers = { vault = vault.downstream }

  vault_credential_context = {
    kv_path = local.foundation_kv_paths.cluster_config
    static = {
      talos_ca_certificate_b64     = module.establish_platform_cilium_hubble_talos_cluster.credentials.client_configuration.ca_certificate
      talos_client_certificate_b64 = module.establish_platform_cilium_hubble_talos_cluster.credentials.client_configuration.client_certificate
      talos_client_key_b64         = module.establish_platform_cilium_hubble_talos_cluster.credentials.client_configuration.client_key
      content_b64                  = base64encode(module.establish_platform_cilium_hubble_talos_cluster.credentials.kubeconfig_raw)
    }
  }
}

resource "vault_kv_secret_v2" "registry_obs_target_cilium_hubble" {
  provider = vault.downstream

  mount = local.state.security_vault_downstream_tenants.vault_downstream_tenants.registry_mount
  name  = "platform/observability-targets/cilium-hubble"
  data_json = jsonencode({
    node_ips      = values(module.establish_platform_cilium_hubble_talos_cluster.topology.hostonly_addresses)
    agent_port    = 9962
    operator_port = 9963
    hubble_port   = 9965
  })
}
