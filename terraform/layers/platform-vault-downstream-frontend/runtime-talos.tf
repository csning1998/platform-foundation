
# Talos runtime resources gated by is_runtime_talos.
locals {
  # This map pulls charts from upstream registries because Downstream Vault deploys before Harbor Origin.
  vault_downstream_chart_repository = {
    cilium = "oci://quay.io/cilium/charts"
  }

  # This map pairs sorted node keys positionally with foundation Bastion addresses.
  bastion_network_nodes = {
    for idx, key in sort(keys(local.talos_nodes)) : key => {
      (local.state.foundation_libvirt_resources.foundation_bastion_network.network_name) = local.state.foundation_libvirt_resources.foundation_bastion_network.addresses[local.vault_downstream_cluster_name][idx]
    }
  }

  vault_workload = {
    namespace       = "vault-downstream"
    service_account = "vault"
  }

  # vault_service_domain allows chart Service subdomains under <namespace>.svc.cluster.local.
  vault_service_domain = "${local.vault_workload.namespace}.svc.cluster.local"

  transit_unseal_consumer = local.registry_bastion.transit_unseal.consumers["${local.foundation_owner_code}-vault-downstream"]

  # These CIDRs bind transit tokens to Vault node IPs on vault-bastion-publish.
  transit_unseal_source_cidrs = [
    for address in local.state.foundation_libvirt_resources.foundation_bastion_network.addresses[local.vault_downstream_cluster_name] : "${split("/", address)[0]}/32"
  ]
}

resource "terraform_data" "talos_inputs_validation" {
  count = local.is_runtime_talos ? 1 : 0
  input = local.vault_downstream_cluster_runtime

  lifecycle {
    precondition {
      condition     = var.talos_config != null && var.helm_chart_version != null && length(local.talos_nodes) > 0
      error_message = "The Talos runtime of vault-downstream requires talos_config, helm_chart_version, and service_config[*].nodes."
    }
  }
}

module "helm_chart_cilium" {
  count  = local.is_runtime_talos ? 1 : 0
  source = "../../modules/kubernetes-addons/helm-chart-cilium"

  helm_config = {
    chart_repository   = local.vault_downstream_chart_repository.cilium
    version            = var.helm_chart_version.cilium
    kubernetes_version = var.talos_config.kubernetes_version
  }
  cilium_config = {
    kubeprism_port = var.talos_config.kubeprism_port
    node_count     = length(local.talos_nodes)
    mtu            = local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.global_mtu
  }
}

# This module uses Bastion pki-leaf-platform via cert-manager because Downstream Vault cannot self-sign its listener.
module "vault_kubernetes_auth_talos" {
  count     = local.is_runtime_talos ? 1 : 0
  source    = "../../modules/vault-provisioning/vault-generic-kubernetes-auth"
  providers = { vault = vault.bastion }

  cluster_name = local.vault_downstream_cluster_name
  pki_config = {
    mount_path           = local.bastion_pki_platform.mount_path
    role_allowed_domains = concat(local.vault_listener_dns_names, [local.vault_service_domain])
    role_allow_ip_sans   = true
    issuer_policy_name   = local.bastion_pki_platform.assignable_policy
    role_ou              = local.state.foundation_libvirt_resources.foundation_pki.map[module.terraform_layer_context.primary.context.pki_key].ou
  }
}

# Talos embeds only Cilium inline; platform-vault-downstream-operators installs cert-manager via helm_release.
module "establish_platform_vault_talos_cluster" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kvm-provisioning/orchestrate/linux-talos-cluster"
  depends_on = [terraform_data.talos_inputs_validation]

  cluster_identity           = module.terraform_layer_context.primary.identity
  cluster_network_map        = { (local.vault_downstream_cluster_name) = module.terraform_layer_context.primary.network }
  network_infrastructure_map = { (local.vault_downstream_cluster_name) = local.state.foundation_libvirt_resources.foundation_topology.infrastructure[local.vault_downstream_cluster_name].network }
  storage_infrastructure_map = local.state.foundation_libvirt_resources.foundation_storage.infrastructure
  bootstrap_config = {
    iso_path         = "${local.state.foundation_libvirt_resources.foundation_paths.packer_output}/talos-${trimprefix(var.talos_config.talos_version, "v")}/metal-amd64.iso"
    inline_manifests = module.helm_chart_cilium[0].inline_manifests
  }
  talos_config  = var.talos_config
  volume_config = local.talos_volume

  node_config = {
    for key, spec in local.talos_nodes : key => merge(spec, {
      extra_networks = local.bastion_network_nodes[key]
    })
  }
}

# This module stores Talos credentials and kubeconfig in Bastion Vault with this cluster's lifecycle.
module "credential_vault_talos" {
  count     = local.is_runtime_talos ? 1 : 0
  source    = "gitlab.com/csning1998-lab/provisioner-vault-credential/gitlab"
  version   = "0.1.3"
  providers = { vault = vault.bastion }

  vault_credential_context = {
    kv_path = local.foundation_kv_paths.cluster_config
    static = {
      talos_ca_certificate_b64     = module.establish_platform_vault_talos_cluster[0].credentials.client_configuration.ca_certificate
      talos_client_certificate_b64 = module.establish_platform_vault_talos_cluster[0].credentials.client_configuration.client_certificate
      talos_client_key_b64         = module.establish_platform_vault_talos_cluster[0].credentials.client_configuration.client_key
      content_b64                  = base64encode(module.establish_platform_vault_talos_cluster[0].credentials.kubeconfig_raw)
    }
  }
}

# This role grants projected ServiceAccount tokens encrypt, decrypt, and renew-self on one transit key.
resource "vault_kubernetes_auth_backend_role" "transit_unseal" {
  count    = local.is_runtime_talos ? 1 : 0
  provider = vault.bastion

  backend                          = module.vault_kubernetes_auth_talos[0].cluster_issuer.auth_path
  role_name                        = "${local.vault_downstream_cluster_name}-transit-unseal"
  bound_service_account_names      = [local.vault_workload.service_account]
  bound_service_account_namespaces = [local.vault_workload.namespace]
  # Match the kube-apiserver audience to let Vault's self-JWT TokenReview mode accept the projected token.
  audience = "https://${module.terraform_layer_context.primary.network_config.service_vip_config.vip}:6443"

  token_policies          = [local.transit_unseal_consumer.policy_name]
  token_no_default_policy = true
  token_type              = "service"
  token_period            = 60 * 60
  token_bound_cidrs       = local.transit_unseal_source_cidrs
}
