
# This output formats a deterministic 15-byte interface alias (v_ + 8 chars + _ + 4 MD5 hex) to fit Linux IFNAMSIZ.
output "alias" {
  description = "Linux network interface alias capped at 15 bytes to satisfy IFNAMSIZ."
  value       = "v_${substr(replace(replace(replace(var.name, "platform-foundation-", ""), "meta-platform-", ""), "-", ""), 0, 8)}_${substr(md5(var.name), 0, 4)}"
}
