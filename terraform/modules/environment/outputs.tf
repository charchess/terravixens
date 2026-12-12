# ============================================================================
# ENVIRONMENT MODULE - OUTPUTS
# ============================================================================

output "cluster_endpoint" {
  description = "Kubernetes API endpoint"
  value       = var.cluster.endpoint
}

output "kubeconfig_path" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Path to generated kubeconfig"
  value       = var.paths.kubeconfig
}

output "talosconfig_path" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Path to generated talosconfig"
  value       = var.paths.talosconfig
}

output "argocd_url" {
  description = "ArgoCD URL"
  value       = "http://${var.argocd.loadbalancer_ip}"
}

# Expose module outputs for advanced use cases
output "talos_cluster" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Talos cluster module outputs"
  value       = module.talos_cluster
  sensitive   = true
}

output "cilium" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Cilium module outputs"
  value       = module.cilium
}

output "argocd" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. ArgoCD module outputs"
  value       = module.argocd
}
