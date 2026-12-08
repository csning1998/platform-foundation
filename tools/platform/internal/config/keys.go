package config

// Centralizes .env key names to prevent drift between reader and writer packages.
const (
	KeyProjectRoot         = "PROJECT_ROOT"
	KeyEnvironmentStrategy = "ENVIRONMENT_STRATEGY"
	KeyAllPackerBases      = "ALL_PACKER_BASES"
	KeyAllTerraformLayers  = "ALL_TERRAFORM_LAYERS"
	KeyVaultToken          = "VAULT_TOKEN"
	KeyHostUID             = "HOST_UID"
	KeyHostGID             = "HOST_GID"
	KeyUname               = "UNAME"
	KeyUhome               = "UHOME"
	KeyPKRVarNetBridge     = "PKR_VAR_NET_BRIDGE"
	KeyPKRVarNetDevice     = "PKR_VAR_NET_DEVICE"
	KeyLibvirtGID          = "LIBVIRT_GID"
	KeySSHPrivateKey       = "SSH_PRIVATE_KEY"

	StrategyNative    = "native"
	StrategyContainer = "container"
)
