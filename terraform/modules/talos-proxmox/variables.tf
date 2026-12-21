variable "cluster_name" { type = string }
variable "cluster_endpoint" { type = string }
variable "talos_version" { type = string }
variable "kubernetes_version" { type = string }
variable "talos_image" { type = string }
variable "pod_subnet" { type = string }
variable "service_subnet" { type = string }
variable "control_plane_nodes" {
  type = map(object({
    name        = string # Talos hostname
    vm_name     = string # Proxmox inventory/display name only
    delivery_ip = string
    ip_address  = string
    internal_ip = string
    mac_address = string
    vm_id       = number
  }))
}
variable "worker_nodes" {
  type = map(object({
    name        = string # Talos hostname
    vm_name     = string # Proxmox inventory/display name only
    delivery_ip = string
    ip_address  = string
    internal_ip = string
    mac_address = string
    vm_id       = number
  }))
}
variable "network_vlan_id" { type = number }
variable "network_prefix" { type = number }
variable "network_gateway" { type = string }
variable "nameservers" { type = list(string) }
variable "internal_vlan_id" { type = number }
variable "internal_prefix" { type = number }

# Additional Talos config documents, e.g. a UserVolumeConfig for a dedicated
# disposable dev PVC disk.
variable "user_volume_configs" {
  type    = list(any)
  default = []
}

# Carries VM IDs so Talos API resources wait for a VM with its seed media.
variable "vm_ready" {
  type = map(string)
}
