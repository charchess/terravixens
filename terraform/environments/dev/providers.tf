provider "proxmox" {
  endpoint = var.proxmox_endpoint
  # Token material is supplied only at runtime through PROXMOX_VE_API_TOKEN
  # from kv/personas/electra/proxmox-dev; it is never a Terraform input/state value.
  insecure = var.proxmox_tls_insecure

  # The NoCloud user-data snippet requires Proxmox SSH transport. Its username
  # and private key are process-only PROXMOX_VE_SSH_* values, never Terraform
  # inputs or state values.
  ssh {}
}

provider "helm" {
  kubernetes = {
    host                   = module.talos.kubernetes_host
    client_certificate     = base64decode(module.talos.kubernetes_client_certificate)
    client_key             = base64decode(module.talos.kubernetes_client_key)
    cluster_ca_certificate = base64decode(module.talos.kubernetes_ca_certificate)
  }
}

provider "kubectl" {
  host                   = module.talos.kubernetes_host
  client_certificate     = base64decode(module.talos.kubernetes_client_certificate)
  client_key             = base64decode(module.talos.kubernetes_client_key)
  cluster_ca_certificate = base64decode(module.talos.kubernetes_ca_certificate)
  load_config_file       = false
}

provider "kubernetes" {
  host                   = module.talos.kubernetes_host
  client_certificate     = base64decode(module.talos.kubernetes_client_certificate)
  client_key             = base64decode(module.talos.kubernetes_client_key)
  cluster_ca_certificate = base64decode(module.talos.kubernetes_ca_certificate)
}
