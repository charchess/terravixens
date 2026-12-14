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

variable "talos_installer_iso_file_id" {
  description = "Existing Talos installer ISO file ID on local storage; local is ISO/import-only."
  type        = string

  validation {
    condition     = can(regex("^local:iso/.+\\.iso$", var.talos_installer_iso_file_id))
    error_message = "talos_installer_iso_file_id must identify an existing ISO on local:iso; VM runtime disks belong on data."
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

  validation {
    condition     = !can(regex("^v1\\.(1[4-9]|[2-9][0-9])\\.", var.cluster.talos_version)) || can(regex("^factory\\.talos\\.dev/(metal-)?installer/[0-9a-f]{64}:v1\\.(1[4-9]|[2-9][0-9])\\.", var.cluster.talos_image))
    error_message = "Talos v1.14+ requires a pinned Image Factory installer reference; ghcr.io/siderolabs/installer is not published for these releases."
  }
}

variable "control_plane_nodes" {
  description = "Exactly one dev-only Talos control-plane identity, sized for the physical dev host."
  type = map(object({
    name        = string
    vm_id       = number
    mac_address = string
    delivery_ip = string
    ip_address  = string
    internal_ip = string
  }))

  validation {
    condition     = length(var.control_plane_nodes) == 1
    error_message = "This capacity-bounded dev host supports exactly one Talos control-plane node."
  }
}

variable "worker_nodes" {
  description = "Exactly two Talos worker identities for the multi-node dev validation topology."
  type = map(object({
    name        = string
    vm_id       = number
    mac_address = string
    delivery_ip = string
    ip_address  = string
    internal_ip = string
  }))

  validation {
    condition     = length(var.worker_nodes) == 2
    error_message = "The advanced dev validation topology requires exactly two workers."
  }
}

variable "network" {
  type = object({
    bridge           = string
    vlan_id          = number
    delivery_vlan_id = number
    trunk_vlan_ids   = list(number)
    interface        = string
    prefix           = number
    gateway          = string
    dns              = list(string)
  })

  validation {
    condition     = var.network.bridge == "vmbr0" && var.network.delivery_vlan_id == 199 && var.network.vlan_id == 208 && var.network.trunk_vlan_ids == tolist([208, 111])
    error_message = "The sole NIC must attach to vmbr0 with native VLAN 199 delivery and ordered VLAN 208/111 trunks."
  }
}

variable "internal_network" {
  description = "VLAN 111 is terminated by Talos on the selected parent NIC and has no gateway or routes."
  type = object({
    vlan_id = number
    prefix  = number
    cidr    = string
  })

  validation {
    condition     = var.internal_network.vlan_id == 111 && var.internal_network.prefix == 24 && var.internal_network.cidr == "192.168.111.0/24"
    error_message = "The internal network must be 192.168.111.0/24 on VLAN 111."
  }
}

variable "openbao_bootstrap_token_path" {
  description = "Ignored, mode-0600 dev-only bootstrap token file for the dev cluster."
  type        = string
}

variable "openbao_fabric_enrollment_token_path" {
  description = "Ignored, mode-0600 dev-only token for the one-shot Fabric Kubernetes-auth enrollment hook."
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
