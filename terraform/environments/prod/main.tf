# ============================================================================
# VIXENS DEV ENVIRONMENT
# ============================================================================
# Uses the shared environment module for DRY infrastructure deployment

locals {
  # Capability contract for hardware video workloads. Keep this declarative:
  # schedulers select tiers, never hostnames or transient driver extension labels.
  video_tier_by_hostname = {
    phoebe = "medium"
  }

  control_plane_nodes_with_video_tier = {
    for key, node in var.control_plane_nodes : key => merge(node, {
      node_labels = merge(try(node.node_labels, {}), {
        "vixens.io/video-tier" = lookup(local.video_tier_by_hostname, node.name, "none")
      })
    })
  }

  worker_nodes_with_video_tier = {
    for key, node in var.worker_nodes : key => merge(node, {
      node_labels = merge(try(node.node_labels, {}), {
        "vixens.io/video-tier" = lookup(local.video_tier_by_hostname, node.name, "none")
      })
    })
  }
}

module "environment" {
  source = "../../modules/environment"

  environment                   = var.environment
  git_branch                    = var.git_branch
  argocd_bootstrap_seed_enabled = false
  cluster                       = var.cluster
  control_plane_nodes           = local.control_plane_nodes_with_video_tier
  control_plane_rollout_order   = var.control_plane_rollout_order
  talos_rollout_enabled         = var.talos_rollout_enabled
  worker_nodes                  = local.worker_nodes_with_video_tier
  paths                         = var.paths
  argocd                        = var.argocd
  cilium_l2                     = var.cilium_l2
  coredns_bootstrap             = var.coredns_bootstrap
}
