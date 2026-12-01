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
    error_message = "dev-talos-proxmox may access only Proxmox dev host 192.168.199.252."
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
    error_message = "dev-talos-proxmox may create VMs only on node proxmox."
  }
}

variable "talos_iso_file_id" {
  description = "Existing Talos installer ISO file ID on local storage, for example local:iso/talos-installer.iso. local is ISO/import-only."
  type        = string

  validation {
    condition     = can(regex("^local:iso/.+\\.iso$", var.talos_iso_file_id))
    error_message = "talos_iso_file_id must identify an existing ISO on local:iso; VM runtime disks belong on data."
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
  description = "Exactly three pre-reserved dev-only Talos control-plane identities on vmbr0."
  type = map(object({
    name        = string
    vm_id       = number
    mac_address = string
    delivery_ip = string
    ip_address  = string
  }))

  validation {
    condition     = length(var.control_plane_nodes) == 3
    error_message = "Production-like dev Talos requires exactly three control-plane nodes."
  }
}

variable "network" {
  type = object({
    bridge    = string
    interface = string
    prefix    = number
    gateway   = string
    dns       = list(string)
  })

  validation {
    condition     = var.network.bridge == "vmbr0"
    error_message = "dev-talos-proxmox may attach only to vmbr0."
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
