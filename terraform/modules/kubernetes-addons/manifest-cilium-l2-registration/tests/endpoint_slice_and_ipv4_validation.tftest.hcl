mock_provider "kubernetes" {}

run "emits_one_endpoint_block_per_address" {
  command = plan

  variables {
    service_config = {
      name               = "example-backend"
      namespace          = "example-owner-l2-announcement"
      endpoint_addresses = ["192.0.2.50", "192.0.2.51"]
      ports = [
        {
          name        = "https"
          port        = 443
          target_port = 8443
        }
      ]
    }
  }

  assert {
    condition     = length(kubernetes_endpoint_slice_v1.main.endpoint) == 2
    error_message = "EndpointSlice must emit one endpoint block per IP address."
  }
}

run "rejects_ipv6_endpoint_address" {
  command = plan

  variables {
    service_config = {
      name               = "example-backend"
      namespace          = "example-owner-l2-announcement"
      endpoint_addresses = ["2001:db8::1"]
      ports = [
        {
          name        = "https"
          port        = 443
          target_port = 8443
        }
      ]
    }
  }

  expect_failures = [var.service_config]
}
