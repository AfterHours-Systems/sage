locals {
  reed_address       = "10.0.0.10"
  talos_version      = "v1.14.9"
  kubernetes_version = "1.37.4"

  # The settings format the cluster was made with. It stays when Talos moves on
  talos_contract = "v1.14.9"
}

# Both come from the environment on the terraform VM. Without a key, reed stays
# out of the VPN
variable "reed_vpn_server" {
  type    = string
  default = ""
}

variable "reed_vpn_key" {
  type      = string
  default   = ""
  sensitive = true
}

resource "talos_image_factory_schematic" "reed" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = [
          "siderolabs/qemu-guest-agent",
          "siderolabs/tailscale",
        ]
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

  # Only a new node boots from it, and talos_machine then installs what is
  # wanted. Replacing the file would need the right to delete on this storage,
  # which reaches the disks of guests terraform must not touch
  lifecycle {
    ignore_changes = [file_name, url]
  }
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
  talos_version = local.talos_contract
}

data "talos_machine_configuration" "reed" {
  cluster_name       = "reed"
  machine_type       = "controlplane"
  cluster_endpoint   = "https://${local.reed_address}:6443"
  machine_secrets    = talos_machine_secrets.reed.machine_secrets
  talos_version      = local.talos_contract
  kubernetes_version = local.kubernetes_version

  config_patches = concat([
    # Both APIs answer through a tunnel too, and by name in the VPN. The cluster
    # itself stays on the internal network, whatever other addresses appear
    yamlencode({
      machine = { certSANs = ["127.0.0.1", "reed.shiin.org"] }
      cluster = { etcd = { advertisedSubnets = ["10.0.0.0/24"] } }
    }),
    yamlencode({
      apiVersion    = "v1alpha1"
      kind          = "KubeAPIServerConfig"
      certExtraSANs = ["127.0.0.1", "reed.shiin.org"]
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
      nodeIP     = { validSubnets = ["10.0.0.0/24"] }
      taints = {
        "node-role.kubernetes.io/control-plane" = { "$patch" = "delete" }
      }
    }),
    ], var.reed_vpn_key == "" ? [] : [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "ExtensionServiceConfig"
      name       = "tailscale"
      environment = [
        "TS_AUTHKEY=${var.reed_vpn_key}",
        "TS_AUTH_ONCE=true",
        "TS_HOSTNAME=reed",
        "TS_ACCEPT_DNS=false",
        "TS_EXTRA_ARGS=--login-server=${var.reed_vpn_server} --accept-routes=false",
      ]
    }),
  ])
}

# Also upgrades: a new version or extension is installed in place, with a
# restart. A single node has nowhere to drain to
resource "talos_machine" "reed" {
  depends_on            = [proxmox_virtual_environment_vm.reed]
  client_configuration  = talos_machine_secrets.reed.client_configuration
  machine_configuration = data.talos_machine_configuration.reed.machine_configuration
  image                 = data.talos_image_factory_urls.reed.urls.installer
  node                  = local.reed_address
  drain_on_upgrade      = false
}

resource "talos_machine_bootstrap" "reed" {
  depends_on           = [talos_machine.reed]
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
