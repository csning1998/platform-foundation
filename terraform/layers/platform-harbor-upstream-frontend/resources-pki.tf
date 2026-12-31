# Listener TLS certificates are issued directly on the host by utils_vault_agent or in-cluster by cert-manager.
# Keeping issuance out of Terraform prevents listener private keys from entering remote state.

