
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    platform_harbor_upstream_frontend = data.terraform_remote_state.platform_harbor_upstream_frontend.outputs
  }
}

# The operator of this component logs in to the Downstream Vault with the JWT-SVID of the SPIRE Parent.
locals {
  terraform_operator_subject = { service = "harbor-upstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
  vault_downstream_url       = "https://${local.state.security_vault_downstream_tenants.vault_downstream_service_vip}:443"
  downstream_kv_paths        = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths
}

locals {
  # Terraform chooses both robot secrets, which reach Harbor and the Downstream Vault through write-only arguments alone.
  # Incrementing robot_secret_version rotates both secrets in one apply.
  robot_secret_version = 2
}

locals {
  proxy_oci = {
    helm_charts = {
      name = "helm-charts"
    }
  }

  proxy_caches = {
    docker_hub = {
      upstream_domain = "docker.io"
      registry_name   = "hub.docker.com"
      endpoint_url    = "https://hub.docker.com"
      provider_name   = "docker-hub"
      project_name    = "docker-proxy"
    }
    k8s_io = {
      upstream_domain = "registry.k8s.io"
      registry_name   = "registry.k8s.io"
      endpoint_url    = "https://registry.k8s.io"
      provider_name   = "docker-registry"
      project_name    = "k8s-proxy"
    }
    quay_io = {
      upstream_domain = "quay.io"
      registry_name   = "quay.io"
      endpoint_url    = "https://quay.io"
      provider_name   = "docker-registry"
      project_name    = "quay-proxy"
    }
    gitlab_com = {
      upstream_domain = "registry.gitlab.com"
      registry_name   = "registry.gitlab.com"
      endpoint_url    = "https://registry.gitlab.com"
      provider_name   = "docker-registry"
      project_name    = "gitlab-proxy"
    }
    gcr_io = {
      upstream_domain = "gcr.io"
      registry_name   = "gcr.io"
      endpoint_url    = "https://gcr.io"
      provider_name   = "docker-registry"
      project_name    = "gcr-proxy"
    }
    ghcr_io = {
      upstream_domain = "ghcr.io"
      registry_name   = "ghcr.io"
      endpoint_url    = "https://ghcr.io"
      provider_name   = "docker-registry"
      project_name    = "ghcr-proxy"
    }
  }
}

locals {
  ansible_extra_vars = {
    provision_harbor_upstream_robot_account_name          = harbor_robot_account.helm_pusher.full_name
    provision_harbor_upstream_fqdn                        = local.state.platform_harbor_upstream_frontend.harbor_endpoint.fqdn
    provision_harbor_upstream_project                     = local.proxy_oci["helm_charts"].name
    provision_harbor_upstream_vault_operator_url          = local.vault_downstream_url
    provision_harbor_upstream_vault_operator_ca_cert_path = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    provision_harbor_upstream_vault_operator_wrapper      = local.terraform_operator.wrapper_name
    provision_harbor_upstream_vault_operator_role_name    = local.terraform_operator.role_name
    provision_harbor_upstream_vault_operator_auth_mount   = local.terraform_operator.auth_mount
    provision_harbor_upstream_robot_account_kv_path       = local.downstream_kv_paths["harbor-upstream"]["frontend"].robot
  }

  ansible_config = {
    root_path      = abspath("${path.root}/../../../ansible")
    inventory_file = "inventory-provision-harbor-upstream-frontend.yaml"
  }

  # Transforms the infra-* inventory structure into a dedicated group for the business logic of this layer
  inventory_data = {
    all = {
      children = {
        harbor_upstream_oci = {
          hosts = {
            for k, v in local.state.platform_harbor_upstream_frontend.generic_cluster.ansible_inventory.data.all.children.primary.hosts : k => merge(v, {
              node_role = "harbor_upstream_oci"
            })
          }
        }
      }
    }
  }
}
