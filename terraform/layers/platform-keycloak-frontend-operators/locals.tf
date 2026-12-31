locals {
  _state_base = var.gitlab_terraform_state_base

  state = {
    foundation_libvirt_resources       = data.terraform_remote_state.foundation_libvirt_resources.outputs
    platform_keycloak_frontend         = data.terraform_remote_state.platform_keycloak_frontend.outputs
    security_vault_downstream_tenants  = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    security_vault_downstream_pki      = data.terraform_remote_state.security_vault_downstream_pki.outputs
    provision_harbor_upstream_frontend = data.terraform_remote_state.provision_harbor_upstream_frontend.outputs
  }

  terraform_operator_subject = { service = "keycloak", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]

  is_runtime_talos        = local.state.platform_keycloak_frontend.runtime.kubernetes_native
  keycloak_cluster_name   = local.state.foundation_libvirt_resources.foundation_topology.identity["keycloak"]["frontend"].cluster_name
  keycloak_owner_code     = local.state.foundation_libvirt_resources.foundation_vault_path.owner_code
  keycloak_service_key    = "keycloak/frontend"
  keycloak_fqdn           = local.state.platform_keycloak_frontend.keycloak_endpoint.fqdn
  vault_downstream_url    = local.state.security_vault_downstream_tenants.vault_downstream_url
  harbor_registry_mirror  = local.state.provision_harbor_upstream_frontend.harbor_upstream_registry_mirror
  harbor_oci_registry_url = "oci://${local.harbor_registry_mirror.host}"
  harbor_robot_kv_path    = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths["harbor-upstream"]["frontend"].robot
  harbor_flux_oci         = local.state.provision_harbor_upstream_frontend.harbor_upstream_flux_oci

  keycloak_kubeconfig = local.is_runtime_talos ? yamldecode(base64decode(ephemeral.vault_kv_secret_v2.keycloak_cluster[0].data["content_b64"])) : null

  keycloak_api_server_connection = local.is_runtime_talos ? {
    host               = local.keycloak_kubeconfig.clusters[0].cluster.server
    ca_cert            = base64decode(local.keycloak_kubeconfig.clusters[0].cluster["certificate-authority-data"])
    client_certificate = base64decode(local.keycloak_kubeconfig.users[0].user["client-certificate-data"])
    client_key         = base64decode(local.keycloak_kubeconfig.users[0].user["client-key-data"])
    } : {
    host               = null
    ca_cert            = null
    client_certificate = null
    client_key         = null
  }

  required_operator_crds = toset([
    "certificates.cert-manager.io",
    "clusterissuers.cert-manager.io",
    "clustersecretstores.external-secrets.io",
    "externalsecrets.external-secrets.io",
    "ocirepositories.source.toolkit.fluxcd.io",
    "helmrepositories.source.toolkit.fluxcd.io",
    "kustomizations.kustomize.toolkit.fluxcd.io",
  ])

  required_external_secrets_webhooks = toset([
    "externalsecret-validate",
    "secretstore-validate",
  ])

  flux_bootstrap = local.is_runtime_talos && var.flux_config != null && try(var.flux_config.enabled, false) ? {
    namespace            = "flux-system"
    repository_name      = var.flux_config.repository_name
    oci_url              = local.harbor_flux_oci[local.keycloak_owner_code].services[local.keycloak_service_key]
    artifact_tag         = var.flux_config.artifact_tag
    interval             = var.flux_config.interval
    auth_secret_name     = var.flux_config.auth_secret_name
    helm_repository_name = "harbor-upstream-charts"
    helm_repository_url  = local.harbor_registry_mirror.chart_repository
    cluster_vars_name    = "cluster-vars"
    ca_secret_name       = "oci-registry-ca"
    ca_cert_pem          = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
    cluster_vars = {
      CLUSTER_NAME      = local.keycloak_cluster_name
      OWNER_CODE        = local.keycloak_owner_code
      VAULT_URL         = local.vault_downstream_url
      HARBOR_HOST       = local.harbor_registry_mirror.host
      KEYCLOAK_HOSTNAME = local.keycloak_fqdn
    }
    kustomizations = {
      operators = {
        path          = "./operators"
        prune         = true
        common_labels = { "platform.io/flux-unit" = "operators" }
        depends_on    = []
      }
      workloads = {
        path          = "./workloads"
        prune         = true
        common_labels = { "platform.io/flux-unit" = "workloads" }
        depends_on    = ["operators"]
      }
    }
  } : null
}
