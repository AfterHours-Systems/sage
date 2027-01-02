resource "proxmox_virtual_environment_firewall_options" "reed" {
  depends_on = [proxmox_virtual_environment_firewall_rules.reed]
  node_name  = proxmox_virtual_environment_vm.reed.node_name
  vm_id      = proxmox_virtual_environment_vm.reed.vm_id

  enabled       = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"
  dhcp          = false
  ndp           = true
}

resource "proxmox_virtual_environment_firewall_rules" "reed" {
  node_name = proxmox_virtual_environment_vm.reed.node_name
  vm_id     = proxmox_virtual_environment_vm.reed.vm_id

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = local.terraform_address
    dest    = local.reed_address
    proto   = "tcp"
    dport   = "6443,50000"
    comment = "terraform reaches Kubernetes and Talos"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = local.terraform_address
    dest    = local.reed_address
    proto   = "tcp"
    dport   = "8080"
    comment = "the terraform VM reports its errors"
  }
}
