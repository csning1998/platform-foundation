mock_provider "kubernetes" {}

variables {
  service_config = {
    name               = "example-backend"
    namespace          = "example-owner-l2-announcement"
    endpoint_addresses = ["192.0.2.50"]
    ports = [
      {
        name        = "https"
        port        = 443
        target_port = 8443
      }
    ]
  }
}

run "creates_selectorless_service_and_endpoint_slice" {
  command = plan

  assert {
    condition     = kubernetes_service_v1.main.spec[0].type == "LoadBalancer"
    error_message = "Service type must be LoadBalancer."
  }

  assert {
    condition     = length(coalesce(kubernetes_service_v1.main.spec[0].external_ips, [])) == 0
    error_message = "Service must not declare spec.externalIPs."
  }

  assert {
    condition     = length(coalesce(kubernetes_service_v1.main.spec[0].selector, {})) == 0
    error_message = "Service must not declare spec.selector."
  }

  assert {
    condition     = kubernetes_endpoint_slice_v1.main.metadata[0].labels["kubernetes.io/service-name"] == "example-backend"
    error_message = "EndpointSlice must link to the Service via kubernetes.io/service-name."
  }

  assert {
    condition     = kubernetes_endpoint_slice_v1.main.metadata[0].labels["endpointslice.kubernetes.io/managed-by"] == "terraform"
    error_message = "EndpointSlice must declare endpointslice.kubernetes.io/managed-by."
  }
}

run "rejects_invalid_ipv4_endpoint_address" {
  command = plan

  variables {
    service_config = {
      name               = "example-backend"
      namespace          = "example-owner-l2-announcement"
      endpoint_addresses = ["not-an-ip"]
      ports = [
        {
          name        = "https"
          port        = 443
          target_port = 8443
        }
      ]
    }
  }

  expect_failures = [
    var.service_config,
  ]
}
