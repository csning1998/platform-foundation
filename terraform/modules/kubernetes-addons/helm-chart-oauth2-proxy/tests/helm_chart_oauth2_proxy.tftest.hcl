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

  assert {
    condition     = can(tolist(yamldecode(helm_release.proxy.values[0]).extraArgs))
    error_message = "oauth2-proxy 10.7.1 extraArgs must be a list of CLI flags so multi-value upstream and email-domain entries do not render as bracketed Go strings."
  }

  assert {
    condition     = can(tolist(yamldecode(helm_release.proxy.values[0]).extraArgs)) ? (contains(yamldecode(helm_release.proxy.values[0]).extraArgs, "--upstream=http://ui-backend.example-proxy.svc:80") && contains(yamldecode(helm_release.proxy.values[0]).extraArgs, "--email-domain=*")) : false
    error_message = "extraArgs list must emit individual --upstream= and --email-domain= flags."
  }
}

run "mounts_optional_provider_ca_config_map_and_flag" {
  command = plan

  variables {
    proxy_config = {
      existing_secret_name = "example-oauth-secret"
      oidc_issuer_url      = "https://idp.example.invalid/realms/example"
      redirect_url         = "https://ui.example.invalid/oauth2/callback"
      upstreams            = ["http://ui-backend.example-proxy.svc:80"]
      provider_ca_config_map = {
        name = "example-ca-bundle"
      }
    }
  }

  assert {
    condition     = can(tolist(yamldecode(helm_release.proxy.values[0]).extraArgs)) ? contains(yamldecode(helm_release.proxy.values[0]).extraArgs, "--provider-ca-file=/etc/oauth2-proxy/ca/ca.crt") : false
    error_message = "provider_ca_config_map must emit --provider-ca-file=/etc/oauth2-proxy/ca/ca.crt."
  }

  assert {
    condition     = contains(keys(yamldecode(helm_release.proxy.values[0])), "extraVolumes") && contains(keys(yamldecode(helm_release.proxy.values[0])), "extraVolumeMounts")
    error_message = "provider_ca_config_map must configure extraVolumes and extraVolumeMounts."
  }
}
