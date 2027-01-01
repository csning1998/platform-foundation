
# These SANs exclude localhost and bare Service names because pki-leaf-platform allows only platform and cluster domains.
locals {
  vault_listener_dns_names    = local.state.foundation_libvirt_resources.foundation_pki.map[module.terraform_layer_context.primary.context.pki_key].dns_san
  vault_listener_ip_addresses = concat([module.terraform_layer_context.primary.network_config.service_vip_config.vip], module.terraform_layer_context.primary.network.node_ips)
}

moved {
  from = local_file.listener_ca_chain
  to   = local_file.listener_issuer_chain
}

# Persists the listener issuer chain in tls/ for Downstream layer Vault providers.
resource "local_file" "listener_issuer_chain" {
  content              = local.listener_issuer_chain_pem
  filename             = "${path.root}/tls/listener-ca-chain.crt"
  file_permission      = "0644"
  directory_permission = "0755"
}
