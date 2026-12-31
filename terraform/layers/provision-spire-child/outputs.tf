
output "spire_child" {
  description = "SPIRE child trust domain coordinates, server SPIFFE ID, JWT issuer, and downstream Vault auth mount path."
  value = {
    trust_domain             = local.spiffe_trust_domain
    server_spiffe_id         = local.spiffe_workload_id.child_server
    upstream_agent_alias     = local.spiffe_workload_id.upstream_agent_alias
    jwt_issuer               = local.spire_child_jwt_issuer
    jwt_svid_auth_mount_path = vault_jwt_auth_backend.spire_child.path
  }
}

output "spire_child_agent_endpoint" {
  description = "Address and port at which the agents of downstream VMs attest to the child SPIRE server."
  value = {
    address      = local.spire_child_agent_vip
    port         = local.spire_child_agent_port
    trust_domain = local.spiffe_trust_domain
  }
}

output "spire_child_api_server" {
  description = "Coordinates for direct SPIRE Parent JWT-SVID authentication to the Child Kubernetes API for spire-server exec."
  value = {
    url          = local.spire_child_api_server_vip_url
    ca_cert_b64  = base64encode(data.kubernetes_config_map_v1.root_ca.data["ca.crt"])
    jwt_audience = local.state.platform_spire_child.spire_child_endpoints.kubernetes_jwt_audience
  }
}
