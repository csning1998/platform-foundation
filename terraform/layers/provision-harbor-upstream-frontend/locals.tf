
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    platform_harbor_upstream_frontend = data.terraform_remote_state.platform_harbor_upstream_frontend.outputs
    platform_harbor_upstream_addons   = data.terraform_remote_state.platform_harbor_upstream_addons.outputs
  }
}

# Authenticates this component operator to Downstream Vault with a SPIRE Parent JWT-SVID.
locals {
  terraform_operator_subject = { service = "harbor-upstream", component = "frontend" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]
  vault_downstream_url       = "https://${local.state.security_vault_downstream_tenants.vault_downstream_service_vip}:443"
  downstream_kv_paths        = local.state.security_vault_downstream_tenants.foundation_vault_path.kv_paths
  harbor_runtime             = local.state.platform_harbor_upstream_frontend.runtime
  harbor_node_ips            = local.harbor_runtime.name == "talos" ? local.state.platform_harbor_upstream_frontend.talos_cluster.node_ips : (local.harbor_runtime.name == "rke2" ? local.state.platform_harbor_upstream_frontend.rke2_cluster.node_ips : local.state.platform_harbor_upstream_frontend.generic_cluster.node_exporter_targets.ips)
}

# Rotating the timestamp resource updates robot_secret_version and triggers robot credential rotation in lockstep.
resource "time_rotating" "robot_secret" {
  rotation_days = 30
}

locals {
  robot_secret_version = time_rotating.robot_secret.unix
}

locals {
  proxy_oci = {
    helm_charts = {
      name   = "helm-charts"
      public = false
    }
  }

  proxy_caches = {
    docker_hub = {
      upstream_domain = "docker.io"
      registry_name   = "hub.docker.com"
      endpoint_url    = "https://hub.docker.com"
      provider_name   = "docker-hub"
      project_name    = "proxy-docker"
    }
    k8s_io = {
      upstream_domain = "registry.k8s.io"
      registry_name   = "registry.k8s.io"
      endpoint_url    = "https://registry.k8s.io"
      provider_name   = "docker-registry"
      project_name    = "proxy-kubernetes-registry"
    }
    quay_io = {
      upstream_domain = "quay.io"
      registry_name   = "quay.io"
      endpoint_url    = "https://quay.io"
      provider_name   = "docker-registry"
      project_name    = "proxy-quay"
    }
    gitlab_com = {
      upstream_domain = "registry.gitlab.com"
      registry_name   = "registry.gitlab.com"
      endpoint_url    = "https://registry.gitlab.com"
      provider_name   = "docker-registry"
      project_name    = "proxy-gitlab"
    }
    gcr_io = {
      upstream_domain = "gcr.io"
      registry_name   = "gcr.io"
      endpoint_url    = "https://gcr.io"
      provider_name   = "docker-registry"
      project_name    = "proxy-google-container-registry"
    }
    ghcr_io = {
      upstream_domain = "ghcr.io"
      registry_name   = "ghcr.io"
      endpoint_url    = "https://ghcr.io"
      provider_name   = "docker-registry"
      project_name    = "proxy-github-container-registry"
    }
  }
}

locals {
  flux_oci_sources = {
    "keycloak/frontend" = {
      path = abspath("${path.root}/../platform-keycloak-frontend/flux")
      tag  = "v1"
    }
    "cilium/hubble" = {
      path = abspath("${path.root}/../platform-cilium-hubble/flux")
      tag  = "v1"
    }
  }

  flux_oci_artifacts = [
    for service, cfg in local.flux_oci_sources : {
      service  = service
      path     = cfg.path
      oci_url  = "${local.flux_projects[local.flux_local_owner_code].services[service]}:${cfg.tag}"
      kv_path  = vault_kv_secret_v2.flux_pusher_creds[local.flux_local_owner_code].name
      revision = "local-${cfg.tag}-${substr(sha256(join("", [for f in sort(fileset(cfg.path, "**")) : "${f}:${filesha256("${cfg.path}/${f}")}"])), 0, 12)}"
    }
  ]

  ansible_extra_vars = {
    provision_harbor_upstream_robot_account_name          = harbor_robot_account.helm_pusher.full_name
    provision_harbor_upstream_fqdn                        = local.state.platform_harbor_upstream_frontend.harbor_upstream_endpoint.fqdn
    provision_harbor_upstream_project                     = local.proxy_oci["helm_charts"].name
    provision_harbor_upstream_vault_operator_url          = local.vault_downstream_url
    provision_harbor_upstream_vault_operator_ca_cert_path = local.state.security_vault_downstream_tenants.vault_downstream_ca_cert_path
    provision_harbor_upstream_vault_operator_wrapper      = local.terraform_operator.wrapper_name
    provision_harbor_upstream_vault_operator_spiffe_id    = "/${local.state.security_vault_downstream_tenants.foundation_vault_path.owner_code}/terraform-operator/${local.terraform_operator_subject.service}/${local.terraform_operator_subject.component}"
    provision_harbor_upstream_vault_operator_role_name    = local.terraform_operator.role_name
    provision_harbor_upstream_vault_operator_auth_mount   = local.terraform_operator.auth_mount
    provision_harbor_upstream_robot_account_kv_path       = local.downstream_kv_paths["harbor-upstream"]["frontend"].robot
    provision_harbor_upstream_flux_oci_artifacts          = jsonencode(local.flux_oci_artifacts)
  }

  ansible_config = {
    root_path      = abspath("${path.root}/../../../ansible")
    inventory_file = "inventory-provision-harbor-upstream-frontend.yaml"
  }

  inventory_data = {
    all = {
      children = {
        harbor_upstream_oci = {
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
