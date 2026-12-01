output "kubeconfig" {
  value     = talos_cluster_kubeconfig.this.kubeconfig_raw
  sensitive = true
}

output "talosconfig" {
  value     = data.talos_client_configuration.this.talos_config
  sensitive = true
}

output "kubernetes_host" {
  value = talos_cluster_kubeconfig.this.kubernetes_client_configuration.host
}

output "kubernetes_client_certificate" {
  value     = talos_cluster_kubeconfig.this.kubernetes_client_configuration.client_certificate
  sensitive = true
}

output "kubernetes_client_key" {
  value     = talos_cluster_kubeconfig.this.kubernetes_client_configuration.client_key
  sensitive = true
}

output "kubernetes_ca_certificate" {
  value     = talos_cluster_kubeconfig.this.kubernetes_client_configuration.ca_certificate
  sensitive = true
}

output "control_plane_ips" {
  value = { for name, node in var.control_plane_nodes : name => node.ip_address }
}

# Used only to create first-boot NoCloud seed media before the VM is started.
output "initial_machine_configurations" {
  value     = { for name, config in data.talos_machine_configuration.control_plane : name => config.machine_configuration }
  sensitive = true
}
