
# Dedicated Prometheus/Alloy scraping identity scoped to admin:Prometheus only.
resource "minio_iam_user" "this" {
  name          = var.account_config.user_name
  force_destroy = true
}

# aminueza/minio 3.12.0 does not expose secret_key_wo on minio_iam_service_account.
resource "minio_iam_service_account" "this" {
  target_user = minio_iam_user.this.name
}

resource "minio_iam_policy" "this" {
  name = "${var.account_config.user_name}-policy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["admin:Prometheus"],
        Resource = "*"
      }
    ]
  })
}

resource "minio_iam_user_policy_attachment" "this" {
  user_name   = minio_iam_user.this.name
  policy_name = minio_iam_policy.this.name
}

locals {
  # jwt_header and jwt_payload mirror the JWT format produced by mc admin prometheus generate.
  jwt_header = jsonencode({ alg = "HS512", typ = "JWT" })
  jwt_payload = jsonencode({
    iss = "prometheus"
    sub = minio_iam_service_account.this.access_key
    exp = 4899220000 # fixed, 2125-04-01, non-rotating secret pattern
  })

  jwt_header_b64  = replace(replace(replace(base64encode(local.jwt_header), "+", "-"), "/", "_"), "=", "")
  jwt_payload_b64 = replace(replace(replace(base64encode(local.jwt_payload), "+", "-"), "/", "_"), "=", "")

  jwt_signing_input = "${local.jwt_header_b64}.${local.jwt_payload_b64}"
  jwt               = "${local.jwt_signing_input}.${jsondecode(ephemeral.local_command.jwt_signature.stdout).signature}"
}

# sign-jwt.sh reads JSON on stdin in Python to compute HS512 without exposing secrets in argv or state.
ephemeral "local_command" "jwt_signature" {
  command   = "bash"
  arguments = ["${path.module}/scripts/sign-jwt.sh"]
  stdin = jsonencode({
    secret        = minio_iam_service_account.this.secret_key
    signing_input = local.jwt_signing_input
  })
}

resource "vault_kv_secret_v2" "this" {
  mount = "secret"
  name  = var.account_config.vault_secret_path

  data_json_wo = jsonencode({
    access_key   = minio_iam_service_account.this.access_key
    secret_key   = minio_iam_service_account.this.secret_key
    bearer_token = local.jwt
  })
  data_json_wo_version = var.account_config.secret_version
}
