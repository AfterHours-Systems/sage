resource "proxmox_virtual_environment_vm" "pelican" {
  name      = "pelican"
  node_name = "h5"
  vm_id     = 102

  agent {
    enabled = true
  }

  cpu {
    cores = 4
    type  = "host"
  }

  memory {
    dedicated = 16384
  }

  disk {
    datastore_id = "local"
    file_format  = "qcow2"
    interface    = "virtio0"
    import_from  = proxmox_download_file.debian_trixie.id
    iothread     = true
    discard      = "on"
    size         = 100
  }

  network_device {
    bridge = "vnet0"
  }

  operating_system {
    type = "l26"
  }

  initialization {
    datastore_id        = "local"
    vendor_data_file_id = "local:snippets/cloud-init-agent.yml"

    ip_config {
      ipv4 {
        address = "dhcp"
      }
      ipv6 {
        address = "dhcp"
      }
    }

    user_account {
      username = "debian"
      keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILwoNxJ2/Rvy+r48OhkjD5ZuUKW8bNp/Rib/gBgwbAKb",
      ]
    }
  }

  # The image is only read when the VM is created, so a newer one never
  # replaces a running VM
  lifecycle {
    ignore_changes = [disk[0].import_from]
  }
}
