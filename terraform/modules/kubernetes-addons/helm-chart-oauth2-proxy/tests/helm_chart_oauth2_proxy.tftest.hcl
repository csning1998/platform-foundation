mock_provider "helm" {}

variables {
  helm_config = {
    chart_repository = "https://charts.example.invalid"
    namespace        = "example-proxy"
  }
  proxy_config = {
    existing_secret_name = "example-oauth-secret"
    oidc_issuer_url      = "https://idp.example.invalid/realms/example"
    redirect_url         = "https://ui.example.invalid/oauth2/callback"
    upstreams            = ["http://ui-backend.example-proxy.svc:80"]
  }
}

run "renders_oauth2_proxy_with_existing_secret" {
  command = plan

  assert {
    condition     = output.release.version == "10.7.1"
    error_message = "Default oauth2-proxy chart version must be 10.7.1."
  }

  assert {
    condition     = yamldecode(helm_release.proxy.values[0]).config.existingSecret == "example-oauth-secret"
    error_message = "Helm values must reference config.existingSecret."
  }
}
