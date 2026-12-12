# ============================================================================
# VIXENS DEV ENVIRONMENT
# ============================================================================
# Uses the shared environment module for DRY infrastructure deployment

module "environment" {
  source = "../../modules/environment"

  environment                   = var.environment
  git_repository_url            = "https://github.com/charchess/vixens-core.git"
  git_branch                    = "prod-stable"
  git_overlay_path              = "argocd/overlays/prod"
  allow_argocd_teardown         = false
  argocd_bootstrap_seed_enabled = false
  cluster                       = var.cluster
  control_plane_nodes           = var.control_plane_nodes
  control_plane_rollout_order   = var.control_plane_rollout_order
  talos_rollout_enabled         = var.talos_rollout_enabled
  worker_nodes                  = var.worker_nodes
  paths                         = var.paths
  argocd                        = var.argocd
  # Core owns production Cilium L2 CRs; legacy Terraform resources remain inventory-only.
  cilium_l2         = null
  coredns_bootstrap = var.coredns_bootstrap
}
