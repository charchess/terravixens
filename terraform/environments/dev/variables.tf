variable "deployment_enabled" {
  description = "Explicit apply gate for this isolated development environment."
  type        = bool
  default     = false
}

variable "proxmox_endpoint" {
  description = "The sole allowed Proxmox API endpoint for this root."
  type        = string
  default     = "https://192.168.199.252:8006/api2/json"

  validation {
    condition     = var.proxmox_endpoint == "https://192.168.199.252:8006/api2/json"
    error_message = "dev may access only Proxmox dev host 192.168.199.252."
  }
}

variable "proxmox_tls_insecure" {
  description = "Allow only an explicitly reviewed self-signed Proxmox certificate."
  type        = bool
  default     = false
}

variable "proxmox_node_name" {
  type    = string
  default = "proxmox"

  validation {
    condition     = var.proxmox_node_name == "proxmox"
    error_message = "dev may create VMs only on node proxmox."
  }
}

variable "talos_nocloud_iso_file_id" {
  description = "Existing Talos NoCloud installer ISO file ID on local storage, for example local:iso/talos-v1.11.3-nocloud-amd64.iso. local is ISO/import-only."
  type        = string

  validation {
    condition     = can(regex("^local:iso/[^/]*nocloud[^/]*\\.iso$", var.talos_nocloud_iso_file_id))
    error_message = "talos_nocloud_iso_file_id must identify a Talos NoCloud ISO on local:iso; VM runtime disks belong on data."
  }
}

variable "cluster" {
  type = object({
    name               = string
    endpoint           = string
    talos_version      = string
    talos_image        = string
    kubernetes_version = string
    pod_subnet         = string
    service_subnet     = string
  })

  validation {
    condition     = can(regex("^https://[^/]+:6443$", var.cluster.endpoint))
    error_message = "cluster.endpoint must be an HTTPS Kubernetes API endpoint on port 6443."
  }
}

variable "control_plane_nodes" {
  description = "Exactly one dev-only Talos control-plane identity, sized for the physical dev host."
  type = map(object({
    name        = string
    vm_id       = number
    mac_address = string
    ip_address  = string
    internal_ip = string
  }))

  validation {
    condition     = length(var.control_plane_nodes) == 1
    error_message = "This capacity-bounded dev host supports exactly one Talos control-plane node."
  }
}

variable "network" {
  type = object({
    bridge    = string
    vlan_id   = number
    interface = string
    prefix    = number
    gateway   = string
    dns       = list(string)
  })

  validation {
    condition     = var.network.bridge == "vmbr0" && var.network.vlan_id == 208
    error_message = "The management NIC must attach to vmbr0 as a VLAN 208 trunk."
  }
}

variable "internal_network" {
  description = "Isolated VLAN 111 trunk carried only by Proxmox vmbr111; it has no UDM route or gateway."
  type = object({
    bridge    = string
    interface = string
    vlan_id   = number
    prefix    = number
    cidr      = string
  })

  validation {
    condition     = var.internal_network.bridge == "vmbr111" && var.internal_network.vlan_id == 111 && var.internal_network.prefix == 24 && var.internal_network.cidr == "172.20.111.0/24"
    error_message = "The internal test network must be 172.20.111.0/24 on VLAN 111 through vmbr111."
  }
}

variable "openbao_bootstrap_token_path" {
  description = "Ignored, mode-0600 dev-only bootstrap token file for the dev cluster."
  type        = string
}

variable "git_revision" {
  description = "Reviewed vixens-core revision for the Core-only dev root."
  type        = string
  default     = "main"

  validation {
    condition     = var.git_revision == "main"
    error_message = "This root bootstraps only vixens-core:main dev."
  }
}
