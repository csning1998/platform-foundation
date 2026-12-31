mock_provider "helm" {}

run "pins_patched_ingress_nginx_chart_version" {
  command = plan

  variables {
    chart_config = {
      image_registry = "registry.example.invalid"
      chart_project  = "charts"
    }
  }

  assert {
    condition     = helm_release.ingress_nginx.version == "4.15.1"
    error_message = "microk8s-ingress must default to patched ingress-nginx chart version 4.15.1."
  }
}
