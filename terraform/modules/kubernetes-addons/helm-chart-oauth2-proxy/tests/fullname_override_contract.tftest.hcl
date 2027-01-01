mock_provider "helm" {}

variables {
  helm_config = {
    chart_repository = "https://charts.example.invalid"
    namespace        = "example-proxy"
    release_name     = "hubble-ui-oauth2-proxy"
  }
  proxy_config = {
    existing_secret_name = "example-oauth-secret"
    oidc_issuer_url      = "https://idp.example.invalid/realms/example"
    redirect_url         = "https://ui.example.invalid/oauth2/callback"
    upstreams            = ["http://ui-backend.example-proxy.svc:80"]
  }
}

run "sets_fullname_override_matching_service_name_output" {
  command = plan

  assert {
    condition     = lookup(yamldecode(helm_release.proxy.values[0]), "fullnameOverride", null) == output.release.service_name
    error_message = "Helm values must set fullnameOverride to match output.release.service_name."
  }
}
