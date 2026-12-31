
variable "vault_config" {
  description = "Downstream Vault endpoint and constrained Bastion intermediate PKI mount path signing the CSR."
  type = object({
    endpoint                     = optional(string)
    bastion_pki_inter_mount_path = optional(string)
  })
  default = {}

  validation {
    condition     = try(coalesce(var.vault_config.endpoint, var.vault_endpoint), "") != ""
    error_message = "vault_config.endpoint must be a non-empty string."
  }

  validation {
    condition     = try(coalesce(var.vault_config.bastion_pki_inter_mount_path, var.bastion_pki_inter_mount_path), "") != ""
    error_message = "vault_config.bastion_pki_inter_mount_path must be a non-empty string."
  }
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "vault_endpoint" {
  description = "Deprecated flat Downstream Vault endpoint superseded by vault_config.endpoint."
  type        = string
  default     = null
}

# Transitional Expand-Contract shim; removed after layer callers migrate.
variable "bastion_pki_inter_mount_path" {
  description = "Deprecated flat Bastion intermediate PKI mount path superseded by vault_config.bastion_pki_inter_mount_path."
  type        = string
  default     = null
}

variable "pki_settings" {
  description = "Certificate parameters of the downstream intermediate CA: the common name, and the DNS names which the signing request contains. A signer with permitted DNS Name Constraints rejects a CA certificate without a DNS name inside the permitted subtree."
  type = object({
    intermediate_ca_common_name = string
    intermediate_dns_names      = list(string)
  })

  validation {
    condition     = length(var.pki_settings.intermediate_dns_names) > 0
    error_message = "pki_settings.intermediate_dns_names MUST name at least one DNS name inside the permitted subtree of the signer."
  }
}

variable "pki_roles" {
  description = "Specification map defining certificate issuance parameters and domain constraints per service role."
  type = map(object({
    name            = string
    auth_method     = string
    auth_path       = string
    allowed_domains = list(string)
    ou              = list(string)
    max_ttl         = number
    ttl             = number
  }))
}

variable "pki_engine_config" {
  description = "Mount path and lease duration parameters for the downstream PKI secrets engine."
  type = object({
    path                      = string
    default_lease_ttl_seconds = number
    max_lease_ttl_seconds     = number
  })
}

