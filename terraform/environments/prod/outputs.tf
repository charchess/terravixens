# ============================================================================
# ENVIRONMENT OUTPUTS
# ============================================================================

output "cluster_endpoint" {
  description = "Kubernetes API endpoint"
  value       = module.environment.cluster_endpoint
}

output "kubeconfig_path" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Path to generated kubeconfig"
  value       = module.environment.kubeconfig_path
}

output "talosconfig_path" {
  description = "DEPRECATED: local/bootstrap-only; not a public or inter-repository contract. Path to generated talosconfig"
  value       = module.environment.talosconfig_path
}

output "argocd_url" {
  description = "ArgoCD URL"
  value       = module.environment.argocd_url
}

output "core_repo_url" {
  description = "Canonical Core repository for the production Argo root Application."
  value       = "https://github.com/charchess/vixens-core.git"
}

output "core_target_revision" {
  description = "Canonical Core production channel for the Argo root Application."
  value       = "prod-stable"
}

output "core_overlay_path" {
  description = "Canonical Core production overlay for the Argo root Application."
  value       = "argocd/overlays/prod"
}
