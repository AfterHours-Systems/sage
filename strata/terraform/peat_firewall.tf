resource "proxmox_virtual_environment_firewall_options" "peat" {
  depends_on = [proxmox_virtual_environment_firewall_rules.peat]
  node_name  = proxmox_virtual_environment_vm.peat.node_name
  vm_id      = proxmox_virtual_environment_vm.peat.vm_id

  enabled       = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"
  dhcp          = false
  ndp           = true
}

resource "proxmox_virtual_environment_firewall_rules" "peat" {
  node_name = proxmox_virtual_environment_vm.peat.node_name
  vm_id     = proxmox_virtual_environment_vm.peat.vm_id

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = local.terraform_address
    dest    = local.peat_address
    proto   = "tcp"
    dport   = "22"
    comment = "goansibled installs it"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = local.reed_address
    dest    = local.peat_address
    proto   = "tcp"
    dport   = "5432"
    comment = "reed reaches Postgres"
  }
}
