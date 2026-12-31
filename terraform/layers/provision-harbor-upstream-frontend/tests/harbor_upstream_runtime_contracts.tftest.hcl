mock_provider "vault" {
  alias           = "downstream"
  override_during = plan

  mock_ephemeral "vault_kv_secret_v2" {
    defaults = {
      data = {
        harbor_upstream_admin_password = "mock-admin-password"  # gitleaks:allow
      }
    }
  }
}

mock_provider "harbor" {}
mock_provider "random" {}
mock_provider "time" {}

override_data {
  target = data.terraform_remote_state.security_vault_downstream_tenants
  values = {
    outputs = {
      vault_downstream_service_vip  = "172.16.127.250"
      vault_downstream_ca_cert_path = "variables.tf"
      vault_downstream_operators = {
        harbor-upstream = {
          frontend = {
            auth_mount   = "example-auth"
            role_name    = "example-role"
            wrapper_name = "example-wrapper"
          }
        }
        cilium = {
          hubble = {
            auth_mount   = "example-auth"
            role_name    = "example-cilium-role"
            wrapper_name = "example-wrapper"
          }
        }
        keycloak = {
          frontend = {
            auth_mount   = "example-auth"
            role_name    = "example-keycloak-role"
            wrapper_name = "example-wrapper"
          }
        }
        spire = {
          parent = {
            auth_mount   = "example-auth"
            role_name    = "example-spire-parent-role"
            wrapper_name = "example-wrapper"
          }
        }
      }
      vault_downstream_owners = {
        opgitlab = {
          services = ["gitlab", "harbor"]
        }
        platform-observability = {
          services = ["observability", "host-log-rendezvous"]
        }
      }
      vault_downstream_tenants = {
        registry_mount = "registry"
      }
      foundation_vault_path = {
        owner_code = "example-owner"
        kv_paths = {
          harbor-upstream = {
            frontend = {
              app   = "example-owner/harbor-upstream/frontend/app"
              robot = "example-owner/harbor-upstream/frontend/robot"
            }
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_harbor_upstream_frontend
  values = {
    outputs = {
      runtime = {
        name              = "rke2"
        kubernetes_native = true
      }
      harbor_upstream_endpoint = {
        fqdn        = "harbor-upstream.example.internal"
        listen_ip   = "172.16.128.200"
        service_vip = "172.16.128.250"
        pki_key     = "harbor-upstream-frontend"
      }
      generic_cluster = {
        enabled               = true
        topology_node         = { "node-00" = { id = 1, name = "node-00", ram_size_mib = 4096 } }
        ssh_config_file_path  = "variables.tf"
        node_exporter_targets = { ips = ["172.16.128.200"], port = 9100 }
        ansible_inventory = {
          data = {
            all = {
              children = {
                primary = {
                  hosts = {
                    node-00 = { ansible_host = "172.16.128.200" }
                  }
                }
              }
            }
          }
        }
      }
      rke2_cluster = {
        enabled       = true
        kubeconfig_kv = "example-owner/harbor-upstream/frontend/cluster-config/infrastructure/kubeconfig/example-harbor-upstream-frontend"
        node_ips      = ["172.16.128.200"]
      }
      talos_cluster = {
        enabled       = false
        kubeconfig_kv = null
        node_ips      = null
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.platform_harbor_upstream_addons
  values = {
    outputs = {
      harbor_release = {
        name       = "harbor"
        namespace  = "harbor"
        repository = "https://helm.goharbor.io"
        chart      = "harbor"
        version    = "1.18.0"
      }
      harbor_vip_service = {
        vip  = "172.16.128.250"
        fqdn = "harbor-upstream.example.internal"
      }
    }
  }
}

variables {
  gitlab_terraform_state_base = "https://gitlab.example.com/api/v4/projects/1/terraform/state"
}

run "rke2_runtime_syncs_oci_charts_and_exports_service_vip" {
  command = plan

  assert {
    condition     = length(module.ansible_sync_oci) == 1
    error_message = "RKE2 runtime must keep OCI Helm chart synchronization enabled to populate helm-charts before downstream Talos clusters pull addons."
  }

  assert {
    condition     = lookup(output.harbor_upstream_registry_mirror, "service_vip", null) == "172.16.128.250"
    error_message = "output.harbor_upstream_registry_mirror must export service_vip matching the Vault registry mirror record."
  }

  assert {
    condition     = lookup(local.inventory_data.all.children.harbor_upstream_oci.hosts, "host-terraform-operator-workstation", { ansible_connection = "" }).ansible_connection == "local"
    error_message = "harbor_upstream_oci must execute locally on host-terraform-operator-workstation where helm is installed across all runtimes."
  }
}

run "provisions_flux_oci_project_and_replicates_flux2_chart" {
  command = plan

  assert {
    condition     = harbor_project.proxy_oci["helm_charts"].public == false
    error_message = "helm-charts project must remain private per ADR-119."
  }

  assert {
    condition     = !contains(keys(harbor_project.proxy_oci), "flux_manifests")
    error_message = "Flat shared flux-manifests project must be replaced by per-owner isolated Flux projects."
  }

  assert {
    condition     = contains(keys(harbor_replication.charts), "flux2") && try(one(harbor_replication.charts["flux2"].filters).name, "") == "fluxcd-community/charts/flux2"
    error_message = "Harbor chart replication must mirror fluxcd-community/charts/flux2 into helm-charts."
  }

  assert {
    condition = (
      harbor_project.flux_projects["example-owner"].name == "flux-example-owner" &&
      harbor_project.flux_projects["opgitlab"].name == "flux-opgitlab" &&
      harbor_project.flux_projects["platform-observability"].name == "flux-platform-observability" &&
      harbor_project.flux_projects["opgitlab"].public == true
    )
    error_message = "Harbor must provision isolated public flux-<project_code> projects for local and external owners."
  }

  assert {
    condition = (
      harbor_robot_account.flux_pusher["opgitlab"].level == "project" &&
      harbor_robot_account.flux_pusher["platform-observability"].level == "project" &&
      harbor_robot_account.flux_pusher["example-owner"].level == "project"
    )
    error_message = "Each Flux Harbor project must have its own project-scoped pusher robot account."
  }

  assert {
    condition = (
      output.harbor_upstream_flux_oci["example-owner"].services["cilium/hubble"] == "oci://harbor-upstream.example.internal/flux-example-owner/cilium/hubble" &&
      output.harbor_upstream_flux_oci["example-owner"].services["keycloak/frontend"] == "oci://harbor-upstream.example.internal/flux-example-owner/keycloak/frontend" &&
      !contains(keys(output.harbor_upstream_flux_oci["example-owner"].services), "spire/parent") &&
      !contains(keys(output.harbor_upstream_flux_oci["example-owner"].services), "harbor-upstream/frontend")
    )
    error_message = "Local Flux project must expose post-Harbor services only and exclude upstream bases per ADR-180."
  }

  assert {
    condition = (
      output.harbor_upstream_flux_oci["opgitlab"].services["gitlab"] == "oci://harbor-upstream.example.internal/flux-opgitlab/gitlab" &&
      output.harbor_upstream_flux_oci["platform-observability"].services["observability"] == "oci://harbor-upstream.example.internal/flux-platform-observability/observability"
    )
    error_message = "External owner Flux projects must partition OCI URLs per service."
  }

  assert {
    condition     = contains(keys(jsondecode(vault_kv_secret_v2.registry_harbor_mirror.data_json)), "flux_projects")
    error_message = "Vault registry mirror record must publish structured flux_projects coordinates for downstream owners."
  }

  assert {
    condition     = strcontains(module.ansible_sync_oci[0].inventory.content, filesha256("${abspath("${path.root}/../../../ansible")}/collections/ansible_collections/csning1998/platform_foundation/roles/provision_harbor_upstream/defaults/main.yaml"))
    error_message = "ansible_sync_oci status_trigger must hash provision_harbor_upstream/defaults/main.yaml to re-run chart sync when chart entries change."
  }

  assert {
    condition = (
      contains(keys(local.ansible_extra_vars), "provision_harbor_upstream_flux_oci_artifacts") &&
      length(jsondecode(try(local.ansible_extra_vars.provision_harbor_upstream_flux_oci_artifacts, "[]"))) == 2
    )
    error_message = "provision-harbor-upstream-frontend must pass both local Flux OCI artifacts (keycloak/frontend and cilium/hubble) to provision_harbor_upstream."
  }
}

run "talos_runtime_uses_runtime_agnostic_status_trigger_with_addons_dependency" {
  command = plan

  override_data {
    target = data.terraform_remote_state.platform_harbor_upstream_frontend
    values = {
      outputs = {
        runtime = {
          name              = "talos"
          kubernetes_native = true
        }
        harbor_upstream_endpoint = {
          fqdn        = "harbor-upstream.example.internal"
          listen_ip   = "172.16.128.200"
          service_vip = "172.16.128.250"
          pki_key     = "harbor-upstream-frontend"
        }
        generic_cluster = {
          enabled               = false
          topology_node         = null
          ssh_config_file_path  = null
          node_exporter_targets = null
          ansible_inventory     = null
        }
        rke2_cluster = {
          enabled       = false
          kubeconfig_kv = null
          node_ips      = null
        }
        talos_cluster = {
          enabled       = true
          kubeconfig_kv = "example-owner/harbor-upstream/frontend/cluster-config/infrastructure/kubeconfig/example-harbor-upstream-frontend"
          node_ips      = ["172.16.128.200"]
        }
      }
    }
  }

  assert {
    condition     = length(module.ansible_sync_oci) == 1 && local.harbor_node_ips == ["172.16.128.200"]
    error_message = "Talos runtime must plan ansible_sync_oci without relying on VM-only generic_cluster.topology_node."
  }

  assert {
    condition     = strcontains(module.ansible_sync_oci[0].inventory.content, "172.16.128.200") && strcontains(module.ansible_sync_oci[0].inventory.content, "1.18.0")
    error_message = "ansible_sync_oci status_trigger must track runtime-agnostic node_ips and platform-harbor-upstream-addons harbor_release metadata."
  }
}
