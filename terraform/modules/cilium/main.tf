# ============================================================================
# CILIUM MODULE - OPTIMIZED WITH DRY PRINCIPLE
# ============================================================================
# Eliminates hardcoding by using shared configurations

resource "helm_release" "cilium" {
  name       = var.release_name
  repository = "https://helm.cilium.io/"
  chart      = "cilium"
  version    = var.chart_version
  namespace  = var.namespace

  wait          = true
  wait_for_jobs = true
  timeout       = var.timeout

  values = [yamlencode({
    installCRDs          = true
    kubeProxyReplacement = var.platform.kube_proxy_replacement
    k8sServiceHost       = var.platform.k8s_service_host
    k8sServicePort       = var.platform.k8s_service_port

    l2announcements = {
      enabled = var.platform.l2_announcements_enabled
    }

    k8sClientRateLimit = {
      qps   = 10
      burst = 20
    }

    externalIPs = {
      enabled = var.platform.external_ips_enabled
    }

    ipam = {
      mode = "kubernetes"
    }

    routingMode    = "tunnel"
    tunnelProtocol = "vxlan"

    # DRY: Capabilities from shared module
    securityContext = {
      capabilities = {
        ciliumAgent      = var.cilium_agent_capabilities.add
        cleanCiliumState = var.cilium_clean_capabilities.add
      }
    }

    cgroup = {
      autoMount = {
        enabled = false
      }
      hostRoot = "/sys/fs/cgroup"
    }

    bpf = {
      hostLegacyRouting = true
    }

    hubble = {
      enabled = true
      relay = {
        enabled     = true
        tolerations = var.control_plane_tolerations
      }
      ui = {
        enabled     = false
        tolerations = var.control_plane_tolerations
      }
      metrics = {
        enabled = [
          "dns",
          "drop",
          "tcp",
          "flow",
          "port-distribution",
          "icmp",
          "http"
        ]
      }
      export = {
        static = {
          enabled        = true
          filePath       = "/var/run/cilium/hubble/failed-flows.log"
          fileMaxSizeMb  = 10
          fileMaxBackups = 2
          fileCompress   = false
          allowList = [
            jsonencode({
              verdict = ["DROPPED", "ERROR"]
            })
          ]
          # VLAN_FILTERED is high-volume background noise in prod. It remains
          # available as an aggregate Hubble metric, but is not persisted as
          # per-flow JSON in Loki.
          denyList = [
            jsonencode({
              drop_reason_desc = ["VLAN_FILTERED"]
            })
          ]
          fieldMask = [
            "time",
            "source.namespace",
            "source.pod_name",
            "destination.namespace",
            "destination.pod_name",
            "l4",
            "IP",
            "node_name",
            "is_reply",
            "verdict",
            "drop_reason_desc"
          ]
        }
      }
    }

    operator = {
      replicas    = 1
      tolerations = var.control_plane_tolerations
    }

    # DNS Proxy Configuration
    # Disable transparent mode to fix CoreDNS timeout issues
    # See: vixens-l31o (P0 bug - affects dev + prod)
    dnsProxy = {
      enableTransparentMode = false
    }
  })]

  depends_on = [
    var.talos_cluster_module,
    var.wait_for_k8s_api
  ]
}

# --------------------------------------------------------------------------
# WAIT FOR CILIUM CRDs
# --------------------------------------------------------------------------
resource "null_resource" "wait_for_cilium_crds" {
  count = var.wait_for_cilium_crds ? 1 : 0
  depends_on = [
    helm_release.cilium
  ]

  provisioner "local-exec" {
    command = "bash ${path.module}/wait_for_cilium_crds.sh"

    environment = {
      KUBECONFIG_PATH = var.kubeconfig_path
    }
  }
}

# --------------------------------------------------------------------------
# CILIUM L2 ANNOUNCEMENTS RESOURCES
# --------------------------------------------------------------------------
resource "kubectl_manifest" "cilium_ip_pool" {
  # Feature enablement and CR ownership are distinct: GitOps owns the dev
  # Cilium pool/policy, while Terraform may own them in other roots.
  count = var.cilium_l2 != null ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumLoadBalancerIPPool"
    metadata = {
      name = var.cilium_l2.pool_name
    }
    spec = {
      blocks = [
        for range in var.cilium_l2.pool_ips : {
          start = split("-", range)[0]
          stop  = split("-", range)[1]
        }
      ]
      serviceSelector = {
        matchLabels = {}
      }
    }
  })

  lifecycle {
    # Cilium CR ownership migration must be explicit; never destroy by count drift.
    prevent_destroy = true
  }

  depends_on = [
    null_resource.wait_for_cilium_crds
  ]
}

resource "kubectl_manifest" "cilium_l2_policy" {
  # Feature enablement and CR ownership are distinct: GitOps owns the dev
  # Cilium pool/policy, while Terraform may own them in other roots.
  count = var.cilium_l2 != null ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "cilium.io/v2alpha1"
    kind       = "CiliumL2AnnouncementPolicy"
    metadata = {
      name = var.cilium_l2.policy_name
    }
    spec = {
      externalIPs     = true
      loadBalancerIPs = true
      interfaces      = var.cilium_l2.interfaces
      nodeSelector = {
        matchLabels = var.cilium_l2.node_selector
      }
      serviceSelector = {
        matchLabels = {}
      }
    }
  })

  lifecycle {
    # Cilium CR ownership migration must be explicit; never destroy by count drift.
    prevent_destroy = true
  }

  depends_on = [
    kubectl_manifest.cilium_ip_pool
  ]
}
