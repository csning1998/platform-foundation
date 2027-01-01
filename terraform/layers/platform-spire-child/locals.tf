
locals {
  _state_base = var.gitlab_terraform_state_base
}

locals {
  state = {
    foundation_libvirt_resources      = data.terraform_remote_state.foundation_libvirt_resources.outputs
    security_vault_downstream_tenants = data.terraform_remote_state.security_vault_downstream_tenants.outputs
    platform_spire_parent             = data.terraform_remote_state.platform_spire_parent.outputs
    security_vault_downstream_pki     = data.terraform_remote_state.security_vault_downstream_pki.outputs
  }
}

locals {
  # Authenticates to Downstream Vault via SPIRE Parent JWT-SVID.
  terraform_operator_subject = { service = "spire", component = "child" }
  terraform_operator         = local.state.security_vault_downstream_tenants.vault_downstream_operators[local.terraform_operator_subject.service][local.terraform_operator_subject.component]

  spire_child_cluster_identity = local.state.foundation_libvirt_resources.foundation_topology.identity["spire"]["child"]
  spire_child_cluster_network  = local.state.foundation_libvirt_resources.foundation_topology.network["spire"]["child"]
  spire_child_cluster_name     = local.spire_child_cluster_identity.cluster_name
  spire_child_chart_repository = {
    cilium = "oci://quay.io/cilium/charts"
  }
}

# spire_child_endpoints assigns consecutive static VIPs after the control plane VIP for OIDC, agent, and metrics.
locals {
  spire_child_endpoints = {
    oidc_vip    = cidrhost(local.spire_child_cluster_network.cidr_block, local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.host_vip_offset + 1)
    agent_vip   = cidrhost(local.spire_child_cluster_network.cidr_block, local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.host_vip_offset + 2)
    metrics_vip = cidrhost(local.spire_child_cluster_network.cidr_block, local.state.foundation_libvirt_resources.foundation_network_global.network_baseline.host_vip_offset + 3)
  }
  spire_child_oidc_issuer   = "https://${local.spire_child_endpoints.oidc_vip}"
  spiffe_trust_domain       = local.state.platform_spire_parent.spire_agent_bootstrap.trust_domain
  kubernetes_jwt_audience   = local.spire_child_cluster_name
  kubernetes_operator_group = "spire-owner-operator"
}

# Claim mapping accepts owner operators from SPIRE Child and the platform spire-child operator from SPIRE Parent.
locals {
  spire_parent_operator_sub   = "spiffe://${local.spiffe_trust_domain}/${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}/terraform-operator/spire/child"
  spire_parent_operator_group = "${local.state.foundation_libvirt_resources.foundation_vault_path.owner_code}-spire-child-operator"

  kube_apiserver_authentication_config = yamlencode({
    apiVersion = "apiserver.config.k8s.io/v1"
    kind       = "AuthenticationConfiguration"
    jwt = [
      {
        issuer = {
          url                  = local.spire_child_oidc_issuer
          audiences            = [local.kubernetes_jwt_audience]
          certificateAuthority = base64decode(local.state.security_vault_downstream_pki.vault_bastion_pki_trust_anchors.content_b64)
        }
        claimValidationRules = [{
          expression = "claims.sub.startsWith(\"spiffe://${local.spiffe_trust_domain}/\")"
          message    = "the subject MUST belong to the trust domain ${local.spiffe_trust_domain}"
        }]
        claimMappings = {
          username = { expression = "claims.sub" }
          groups = {
            expression = "claims.sub.split(\"/\").size() > 5 && claims.sub.split(\"/\")[4] == \"terraform-operator\" ? [\"${local.kubernetes_operator_group}:\" + claims.sub.split(\"/\")[3]] : []"
          }
        }
      },
      {
        issuer = {
          url                  = local.state.platform_spire_parent.spire_oidc.discovery_url
          audiences            = [local.kubernetes_jwt_audience]
          certificateAuthority = local.state.platform_spire_parent.spire_oidc.discovery_ca_cert_pem
        }
        claimValidationRules = [{
          expression = "claims.sub == \"${local.spire_parent_operator_sub}\""
          message    = "only the spire-child operator on SPIRE Parent may authenticate"
        }]
        claimMappings = {
          username = { expression = "claims.sub" }
          groups   = { expression = "[\"${local.spire_parent_operator_group}\"]" }
        }
      },
    ]
  })
}
