variable "reed_vpn_address" {
  type    = string
  default = ""
}

resource "kubectl_manifest" "vpn_address" {
  count      = var.reed_vpn_address == "" ? 0 : 1
  depends_on = [kubectl_manifest.argocd]

  yaml_body = yamlencode({
    apiVersion = "metallb.io/v1beta1"
    kind       = "IPAddressPool"
    metadata   = { name = "vpn", namespace = "metallb-system" }
    spec = {
      addresses         = ["${var.reed_vpn_address}/32"]
      autoAssign        = false
      serviceAllocation = { namespaces = ["dns", "envoy-gateway-system"] }
    }
  })
}
