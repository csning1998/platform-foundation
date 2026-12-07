package config

// ProjectCode is the owner code of this repository, which prefixes libvirt resources, Vault KV paths, and identity strings.
const ProjectCode = "platform-foundation"

// DownstreamVaultLayer names the Terraform layer which renders the inventory and unseal variables of the Downstream Vault.
const DownstreamVaultLayer = "platform-vault-downstream-frontend"

// DownstreamVaultTenantsLayer names the Terraform layer which publishes the Downstream Vault coordinates and operator map.
const DownstreamVaultTenantsLayer = "security-vault-downstream-tenants"
