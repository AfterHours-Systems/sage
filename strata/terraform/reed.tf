locals {
  reed_address       = "10.0.0.10"
  talos_version      = "v1.14.9"
  kubernetes_version = "1.37.4"
}

resource "talos_image_factory_schematic" "reed" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = ["siderolabs/qemu-guest-agent"]
      }
    }
  })
}

data "talos_image_factory_urls" "reed" {
  talos_version     = local.talos_version
  schematic_id      = talos_image_factory_schematic.reed.id
  platform          = "nocloud"
  disk_image_format = "qcow2"
}

resource "proxmox_download_file" "talos" {
  content_type = "import"
  datastore_id = "local"
  node_name    = "h5"
  file_name    = "talos-${local.talos_version}-nocloud-amd64.qcow2"
  url          = data.talos_image_factory_urls.reed.urls.disk_image
  overwrite    = false
}

resource "proxmox_virtual_environment_vm" "reed" {
  name            = "reed"
  node_name       = "h5"
  vm_id           = 103
  machine         = "q35"
  bios            = "ovmf"
  scsi_hardware   = "virtio-scsi-pci"
  stop_on_destroy = true

  # Talos has no agent running until its configuration arrives
  agent {
    enabled = true
    wait_for_ip {
      disabled = true
    }
  }

  cpu {
    cores = 4
    type  = "host"
  }

  memory {
    dedicated = 16384
  }

  efi_disk {
    datastore_id = "local"
    file_format  = "qcow2"
    type         = "4m"
  }

  disk {
    datastore_id = "local"
    file_format  = "qcow2"
    interface    = "scsi0"
    import_from  = proxmox_download_file.talos.id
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
    datastore_id = "local"

    dns {
      servers = ["10.0.0.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.reed_address}/24"
        gateway = "10.0.0.1"
      }
    }
  }

  lifecycle {
    ignore_changes = [disk[0].import_from]
  }
}

resource "talos_machine_secrets" "reed" {
  talos_version = local.talos_version
}

data "talos_machine_configuration" "reed" {
  cluster_name       = "reed"
  machine_type       = "controlplane"
  cluster_endpoint   = "https://${local.reed_address}:6443"
  machine_secrets    = talos_machine_secrets.reed.machine_secrets
  talos_version      = local.talos_version
  kubernetes_version = local.kubernetes_version

  config_patches = [
    # Both APIs answer through a tunnel too
    yamlencode({
      machine = { certSANs = ["127.0.0.1"] }
    }),
    yamlencode({
      apiVersion    = "v1alpha1"
      kind          = "KubeAPIServerConfig"
      certExtraSANs = ["127.0.0.1"]
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      auto       = "off"
      hostname   = "reed"
    }),
    yamlencode({
      apiVersion   = "v1alpha1"
      kind         = "UnattendedInstallConfig"
      installer    = { image = data.talos_image_factory_urls.reed.urls.installer }
      provisioning = { diskSelector = { match = "disk.dev_path == \"/dev/sda\"" } }
    }),
    # The only node runs the workloads too
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      taints = {
        "node-role.kubernetes.io/control-plane" = { "$patch" = "delete" }
      }
    }),
  ]
}

resource "talos_machine_configuration_apply" "reed" {
  depends_on                  = [proxmox_virtual_environment_vm.reed]
  client_configuration        = talos_machine_secrets.reed.client_configuration
  machine_configuration_input = data.talos_machine_configuration.reed.machine_configuration
  node                        = local.reed_address
}

resource "talos_machine_bootstrap" "reed" {
  depends_on           = [talos_machine_configuration_apply.reed]
  client_configuration = talos_machine_secrets.reed.client_configuration
  node                 = local.reed_address
}

resource "talos_cluster_kubeconfig" "reed" {
  depends_on           = [talos_machine_bootstrap.reed]
  client_configuration = talos_machine_secrets.reed.client_configuration
  node                 = local.reed_address
}

data "talos_client_configuration" "reed" {
  cluster_name         = "reed"
  client_configuration = talos_machine_secrets.reed.client_configuration
  endpoints            = [local.reed_address]
  nodes                = [local.reed_address]
}

output "reed_talosconfig" {
  value     = data.talos_client_configuration.reed.talos_config
  sensitive = true
}

output "reed_kubeconfig" {
  value     = talos_cluster_kubeconfig.reed.kubeconfig_raw
  sensitive = true
}
