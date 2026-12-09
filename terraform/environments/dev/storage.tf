# Shared dev storage appliance. This is a single Proxmox-hosted Debian VM,
# deliberately isolated from production and from Talos node-local user volumes.
# It exports one dedicated data disk only to the three Talos dev VLAN-208 IPs.

locals {
  nfs_storage = {
    vm_id       = 9200
    name        = "vixens-dev-nfs"
    mac_address = "02:00:00:00:92:00"
    ip_address  = "192.168.208.220/24"
    gateway     = "192.168.208.1"
    dns         = ["1.1.1.1", "9.9.9.9"]
    clients     = ["192.168.208.221", "192.168.208.222", "192.168.208.223"]
    export_path = "/srv/nfs/k8s"
  }

  debian_cloud_image = {
    url       = "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2"
    file_name = "debian-13-genericcloud-amd64.qcow2"
    sha512    = "5edd7292735159fc16780bd3a4316e35a3efd1cfd0bf4f8696ebb59142c764d793a4b274bbae704c7cf63b8de8dc8bff03ac8ec2c4f6e1d5e7bd0d13607afb9b"
  }
}

resource "proxmox_virtual_environment_download_file" "debian_cloud_image" {
  content_type       = "import"
  datastore_id       = "local"
  file_name          = local.debian_cloud_image.file_name
  node_name          = var.proxmox_node_name
  url                = local.debian_cloud_image.url
  checksum           = local.debian_cloud_image.sha512
  checksum_algorithm = "sha512"
  verify             = true
}

resource "local_file" "nfs_cloud_init" {
  filename = "/tmp/vixens-dev-nfs-9200.yaml"
  content = templatefile("${path.module}/templates/nfs-server-cloud-config.yaml.tftpl", {
    export_path = local.nfs_storage.export_path
    clients     = local.nfs_storage.clients
  })
}

# BPG's file resource always requires a Proxmox SSH transport for snippets.
# The approved dev authority is API-token-only; use the authenticated Proxmox
# upload API directly while retaining the artifact hash in Terraform state.
resource "terraform_data" "nfs_cloud_init_upload" {
  triggers_replace = [local_file.nfs_cloud_init.content_sha256]

  provisioner "local-exec" {
    command = <<-EOT
      curl --fail --silent --show-error --insecure \
        -H "Authorization: PVEAPIToken=$PROXMOX_VE_API_TOKEN" \
        -F "content=snippets" \
        -F "filename=@${local_file.nfs_cloud_init.filename};filename=vixens-dev-nfs-9200.yaml" \
        "${var.proxmox_endpoint}/nodes/${var.proxmox_node_name}/storage/local/upload"
    EOT
  }
}

resource "proxmox_virtual_environment_vm" "nfs" {
  depends_on = [terraform_data.nfs_cloud_init_upload]

  name            = local.nfs_storage.name
  node_name       = var.proxmox_node_name
  vm_id           = local.nfs_storage.vm_id
  started         = true
  on_boot         = true
  stop_on_destroy = true
  bios            = "ovmf"
  machine         = "q35"
  scsi_hardware   = "virtio-scsi-pci"
  boot_order      = ["scsi0"]

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 2048
    floating  = 2048
  }

  efi_disk {
    datastore_id      = "data"
    type              = "4m"
    pre_enrolled_keys = false
  }

  disk {
    datastore_id = "data"
    file_id      = proxmox_virtual_environment_download_file.debian_cloud_image.id
    interface    = "scsi0"
    size         = 16
    iothread     = true
  }

  # The NFS export is backed only by this independent virtual disk.
  disk {
    datastore_id = "data"
    interface    = "scsi1"
    size         = 200
    iothread     = true
    serial       = "vixens-nfs-data"
  }

  network_device {
    bridge      = var.network.bridge
    vlan_id     = var.network.vlan_id
    mac_address = local.nfs_storage.mac_address
  }

  initialization {
    datastore_id      = "local"
    interface         = "ide2"
    user_data_file_id = "local:snippets/vixens-dev-nfs-9200.yaml"

    ip_config {
      ipv4 {
        address = local.nfs_storage.ip_address
        gateway = local.nfs_storage.gateway
      }
    }

    dns {
      servers = local.nfs_storage.dns
    }
  }

  agent {
    enabled = true
  }

  operating_system {
    type = "l26"
  }

  lifecycle {
    precondition {
      condition     = var.deployment_enabled
      error_message = "VM creation is disabled until deployment_enabled=true is reviewed."
    }
  }
}

output "nfs_dev_contract" {
  description = "Non-secret dev NFS endpoint contract for the future CSI NFS layer."
  value = {
    address = trimsuffix(local.nfs_storage.ip_address, "/24")
    export  = local.nfs_storage.export_path
    clients = local.nfs_storage.clients
  }
}
