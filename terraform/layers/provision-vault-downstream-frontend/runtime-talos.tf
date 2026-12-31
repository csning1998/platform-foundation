
# Gates every Talos-only resource with count to keep locals null on the VM runtime.
locals {
  vault_downstream_talos_cluster = local.state.platform_vault_downstream_frontend.talos_cluster

  # This map pulls charts from upstream repositories because Downstream Vault precedes Harbor Origin.
  vault_downstream_chart_repository = {
    local_path_provisioner = "oci://ghcr.io/rancher/local-path-provisioner/charts"
    vault                  = "https://helm.releases.hashicorp.com"
  }

  # registry_bastion unwraps JSON-encoded non-secret registry fields marked sensitive by the Vault provider.
  registry_bastion = local.is_runtime_talos ? {
    for field, value in nonsensitive(data.vault_generic_secret.registry_bastion[0].data) : field => jsondecode(value)
  } : null

  vault_downstream_kubeconfig = local.is_runtime_talos ? yamldecode(base64decode(ephemeral.vault_kv_secret_v2.vault_cluster[0].data["content_b64"])) : null

  vault_downstream_api_server_connection = local.is_runtime_talos ? {
    host               = local.vault_downstream_kubeconfig.clusters[0].cluster.server
    ca_cert            = base64decode(local.vault_downstream_kubeconfig.clusters[0].cluster["certificate-authority-data"])
    client_certificate = base64decode(local.vault_downstream_kubeconfig.users[0].user["client-certificate-data"])
    client_key         = base64decode(local.vault_downstream_kubeconfig.users[0].user["client-key-data"])
    } : {
    host               = null
    ca_cert            = null
    client_certificate = null
    client_key         = null
  }

  vault_cluster_instance_id = local.is_runtime_talos ? sha256(trimspace(data.kubernetes_config_map_v1.root_ca[0].data["ca.crt"])) : null

  ansible_config = {
    root_path      = abspath("${path.root}/../../../ansible")
    inventory_file = "inventory-provision-vault-downstream-frontend.yaml"
  }

  inventory_data = {
    all = {
      children = {
        vault_downstream_bootstrap = {
          hosts = {
            "host-terraform-operator-workstation" = {
              ansible_connection         = "local"
              ansible_python_interpreter = "/usr/bin/python3"
            }
          }
        }
      }
    }
  }
}

resource "terraform_data" "talos_inputs_validation" {
  count = local.is_runtime_talos ? 1 : 0
  input = local.vault_downstream_runtime.name

  lifecycle {
    precondition {
      condition     = var.helm_chart_version != null
      error_message = "The Talos runtime of vault-downstream requires helm_chart_version."
    }
    precondition {
      condition = alltrue([
        for crd in ["certificates.cert-manager.io", "clusterissuers.cert-manager.io"] :
        lookup(try(local.state.platform_vault_downstream_operators.required_crds_ready, {}), crd, false)
      ])
      error_message = "platform-vault-downstream-operators must establish certificates.cert-manager.io and clusterissuers.cert-manager.io before applying provision-vault-downstream-frontend."
    }
  }
}

# This data source reads tenant Bastion facts from the Vault registry instead of parent-group-governance state.
data "vault_generic_secret" "registry_bastion" {
  count    = local.is_runtime_talos ? 1 : 0
  provider = vault.bastion
  path     = "registry/${local.foundation_owner_code}/bastion"
}

ephemeral "vault_kv_secret_v2" "vault_cluster" {
  count    = local.is_runtime_talos ? 1 : 0
  provider = vault.bastion
  mount    = "secret"
  name     = local.foundation_kv_paths.cluster_config
}

# Re-checks etcd quorum convergence before Kubernetes API reads during apply.
ephemeral "talos_cluster_health" "this" {
  count = local.is_runtime_talos ? 1 : 0

  client_configuration = {
    ca_certificate     = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_ca_certificate_b64"]
    client_certificate = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_client_certificate_b64"]
    client_key         = ephemeral.vault_kv_secret_v2.vault_cluster[0].data["talos_client_key_b64"]
  }
  control_plane_nodes = values(local.vault_downstream_talos_cluster.hostonly_addresses)
  endpoints           = values(local.vault_downstream_talos_cluster.hostonly_addresses)

  timeout = "10m"
}

# This data source waits for cluster health to prevent provider OpenAPI timeouts against a converging API server.
data "kubernetes_config_map_v1" "root_ca" {
  count      = local.is_runtime_talos ? 1 : 0
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name      = "kube-root-ca.crt"
    namespace = "kube-system"
  }
}

# Configures Vault TokenReview authentication using the cluster VIP and root CA.
module "manifest_vault_token_reviewer" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/manifest-vault-token-reviewer"
  depends_on = [ephemeral.talos_cluster_health.this]
  providers  = { vault = vault.bastion }

  api_server_connection = {
    host    = "https://${local.vault_downstream_endpoint.service_vip}:6443"
    ca_cert = data.kubernetes_config_map_v1.root_ca[0].data["ca.crt"]
  }
  token_review_config = {
    auth_path = local.vault_downstream_talos_cluster.cluster_issuer.auth_path
    delegator_subjects = [
      {
        name      = local.vault_downstream_talos_cluster.cluster_issuer.service_account
        namespace = local.vault_downstream_talos_cluster.cluster_issuer.namespace
      }
    ]
  }
}

module "manifest_cluster_issuer" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/manifest-cluster-issuer"
  depends_on = [terraform_data.talos_inputs_validation, module.manifest_vault_token_reviewer]

  vault_config = {
    address   = local.registry_bastion.vault.endpoint
    auth_path = module.manifest_vault_token_reviewer[0].auth_config.auth_path
    ca_cert   = local.registry_bastion.vault.listener_ca_cert_pem
  }
  issuer_config = local.vault_downstream_talos_cluster.cluster_issuer
}

# This module stores Raft data on each node's Talos user volume to outlive pod replacement.
module "helm_chart_local_path_provisioner" {
  count      = local.is_runtime_talos ? 1 : 0
  source     = "../../modules/kubernetes-addons/helm-chart-local-path-provisioner"
  depends_on = [ephemeral.talos_cluster_health.this]

  helm_config = {
    chart_repository = local.vault_downstream_chart_repository.local_path_provisioner
    version          = var.helm_chart_version.local_path_provisioner
  }
  storage_config = {
    node_path      = local.vault_downstream_talos_cluster.volume_mount_path
    reclaim_policy = "Retain"
  }
}

resource "kubernetes_namespace_v1" "vault" {
  count      = local.is_runtime_talos ? 1 : 0
  depends_on = [ephemeral.talos_cluster_health.this]

  metadata {
    name = local.vault_downstream_talos_cluster.vault_workload.namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "baseline"
      "pod-security.kubernetes.io/audit"   = "baseline"
      "pod-security.kubernetes.io/warn"    = "baseline"
    }
  }
}

# This certificate includes chart cluster DNS names because pki-leaf-platform rejects loopback and bare names.
module "manifest_certificate" {
  count  = local.is_runtime_talos ? 1 : 0
  source = "../../modules/kubernetes-addons/manifest-certificate"

  certificate_config = {
    name         = "vault-listener-tls"
    namespace    = kubernetes_namespace_v1.vault[0].metadata[0].name
    common_name  = local.state.platform_vault_downstream_frontend.listener_identity.common_name
    dns_names    = concat(local.state.platform_vault_downstream_frontend.listener_identity.dns_names, module.helm_chart_vault[0].listener_names.dns_names)
    ip_addresses = local.state.platform_vault_downstream_frontend.listener_identity.ip_addresses
  }
  issuer_ref = module.manifest_cluster_issuer[0].cluster_issuer
}

module "helm_chart_vault" {
  count  = local.is_runtime_talos ? 1 : 0
  source = "../../modules/kubernetes-addons/helm-chart-vault"

  helm_config = {
    chart_repository = local.vault_downstream_chart_repository.vault
    version          = var.helm_chart_version.vault
    namespace        = kubernetes_namespace_v1.vault[0].metadata[0].name
  }
  raft_config = {
    replicas = length(local.vault_downstream_talos_cluster.hostonly_addresses)
  }
  vault_config = {
    tls_secret_name   = module.manifest_certificate[0].certificate.secret_name
    storage_class     = module.helm_chart_local_path_provisioner[0].storage_class.name
    storage_size      = var.vault_config.storage_size
    service_account   = local.vault_downstream_talos_cluster.vault_workload.service_account
    static_local_path = local.vault_downstream_talos_cluster.volume_mount_path
  }
  service_config = {
    external_ip = local.vault_downstream_endpoint.service_vip
  }

  transit_seal_config = merge(local.vault_downstream_talos_cluster.transit_unseal, {
    ca_cert_pem = local.registry_bastion.vault.listener_ca_cert_pem
  })
}

# Initializes the first server on release changes and writes init credentials to Bastion Vault via the proxy.
module "vault_bootstrap" {
  count  = local.is_runtime_talos ? 1 : 0
  source = "../../modules/kvm-provisioning/configure/ansible-runner"

  ansible_config = merge(local.ansible_config, {
    playbook_paths = ["${local.ansible_config.root_path}/playbooks/playbook_provision.yaml"]
  })
  inventory_data = local.inventory_data
  status_trigger = {
    (module.helm_chart_vault[0].vault_servers.namespace) = module.helm_chart_vault[0].vault_servers.release
    cluster_instance_id                                  = local.vault_cluster_instance_id
  }
  extra_vars = {
    provision_vault_downstream_owner_code                      = local.foundation_owner_code
    provision_vault_downstream_vault_operator_url              = "{{ vault_operator_url }}"
    provision_vault_downstream_vault_operator_ca_cert_path     = "{{ vault_operator_ca_cert_path }}"
    provision_vault_downstream_vault_operator_client_cert_path = "{{ vault_operator_client_cert_path }}"
    provision_vault_downstream_vault_operator_client_key_path  = "{{ vault_operator_client_key_path }}"
    provision_vault_downstream_kubeconfig_kv_path              = local.foundation_kv_paths.cluster_config
    provision_vault_downstream_init_kv_path                    = local.foundation_kv_paths.init
    provision_vault_downstream_cluster_instance_id             = local.vault_cluster_instance_id
    provision_vault_downstream_ca_cert_path                    = local.vault_downstream_endpoint.ca_cert_path
    provision_vault_downstream_namespace                       = module.helm_chart_vault[0].vault_servers.namespace
    provision_vault_downstream_container                       = module.helm_chart_vault[0].vault_servers.container
    provision_vault_downstream_seal                            = module.helm_chart_vault[0].vault_servers.seal
    provision_vault_downstream_pods                            = jsonencode(module.helm_chart_vault[0].vault_servers.pods)
    provision_vault_downstream_health_url                      = "https://${local.vault_downstream_endpoint.service_vip}:443/v1/sys/health"
  }
}
