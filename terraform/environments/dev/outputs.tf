output "proxmox_vm_addresses" {
  description = "Planned Talos VM addresses; these identify only the isolated dev cluster."
  value = merge(
    { for name, node in var.control_plane_nodes : name => node.ip_address },
    { for name, node in var.worker_nodes : name => node.ip_address },
  )
}

output "local_state_path" {
  value = "state/terraform.tfstate"
}

output "gitops_root" {
  value = "https://github.com/charchess/vixens-core.git:main#argocd/overlays/dev"
}
