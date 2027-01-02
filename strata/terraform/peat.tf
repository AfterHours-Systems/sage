locals {
  peat_address = "10.0.0.11"
}

resource "proxmox_virtual_environment_vm" "peat" {
  name       = "peat"
  node_name  = "h5"
  vm_id      = 104
  protection = true

  agent {
    enabled = true
  }

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 4096
  }

  disk {
    datastore_id = "local"
    file_format  = "qcow2"
    interface    = "virtio0"
    import_from  = proxmox_download_file.debian_trixie.id
    iothread     = true
    discard      = "on"
    size         = 32
  }

  network_device {
    bridge   = "vnet0"
    firewall = true
  }

  operating_system {
    type = "l26"
  }

  initialization {
    datastore_id        = "local"
    vendor_data_file_id = "local:snippets/cloud-init-agent.yml"

    dns {
      servers = ["10.0.0.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.peat_address}/24"
        gateway = "10.0.0.1"
      }
    }

    user_account {
      username = "debian"
      keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILwoNxJ2/Rvy+r48OhkjD5ZuUKW8bNp/Rib/gBgwbAKb",
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC/F6F/kzxMxGNunBdGONsq9hXoyCIW5LrDk7yEuRBka",
      ]
    }
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [disk[0].import_from]
  }
}
