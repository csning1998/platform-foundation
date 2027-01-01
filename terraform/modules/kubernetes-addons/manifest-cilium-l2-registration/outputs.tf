
output "registration" {
  description = "Coordinates of the selector-less LoadBalancer Service and its linked EndpointSlice."
  value = {
    service_name        = kubernetes_service_v1.main.metadata[0].name
    namespace           = kubernetes_service_v1.main.metadata[0].namespace
    endpoint_slice_name = kubernetes_endpoint_slice_v1.main.metadata[0].name
    address_type        = kubernetes_endpoint_slice_v1.main.address_type
  }
}
