# ============================================================================
# ARGOCD MODULE - SELF-MANAGED BOOTSTRAP (v3.3.0)
# ============================================================================
# This module bootstraps ArgoCD from a local manifest and hands over control
# to GitOps via the App-of-Apps pattern.

# ----------------------------------------------------------------------------
# 0. NAMESPACE
# ----------------------------------------------------------------------------
# Ensure the ArgoCD namespace exists before creating any resources in it.
resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
  }

  # ArgoCD and controllers own runtime metadata; this wait is client-side only.
  lifecycle {
    ignore_changes = [metadata, wait_for_default_service_account]
  }
}

# External Secrets needs its namespace and OpenBao token before ArgoCD hands
# over to GitOps. The token material stays in the ignored .secrets directory.
# This resource owns external-secrets/openbao-token after its declarative import.
resource "kubernetes_namespace" "external_secrets" {
  metadata {
    name = "external-secrets"
  }

  # Kubernetes and the ESO/Argo controllers inject runtime metadata; Terraform
  # owns namespace creation only, as for the ArgoCD bootstrap namespace.
  lifecycle {
    ignore_changes = [metadata, wait_for_default_service_account]
  }
}

resource "kubernetes_secret_v1" "openbao_token" {
  metadata {
    name      = "openbao-token"
    namespace = kubernetes_namespace.external_secrets.metadata[0].name
  }

  data = {
    token = yamldecode(file(var.openbao_bootstrap_token_path)).stringData.token
  }

  type                           = "Opaque"
  wait_for_service_account_token = false

  lifecycle {
    precondition {
      condition = fileexists(var.openbao_bootstrap_token_path) && try(
        trimspace(yamldecode(file(var.openbao_bootstrap_token_path)).stringData.token), ""
      ) != ""
      error_message = "OpenBao bootstrap token file is required: ${var.openbao_bootstrap_token_path}. Create it outside Git with stringData.token before running Terraform."
    }
  }
}

locals {
  argocd_manifests = [
    for f in fileset("${path.module}/bootstrap/manifests", "*.yaml") :
    f
    if !contains(["applications-argoproj-io.yaml", "applicationsets-argoproj-io.yaml", "appprojects-argoproj-io.yaml", "argocd-server-service.yaml"], f)
  ]

  # Template the ArgoCD server service with environment-specific IP
  argocd_server_service = templatefile("${path.module}/bootstrap/manifests/argocd-server-service.yaml.tpl", {
    service_type    = var.argocd_config.service_type
    loadbalancer_ip = var.argocd_config.loadbalancer_ip
  })
}

# ----------------------------------------------------------------------------
# 1. CRDs (apply with kubectl --server-side for large CRDs)
# ----------------------------------------------------------------------------
resource "null_resource" "argocd_crds" {
  count = var.bootstrap_seed_enabled ? 1 : 0

  provisioner "local-exec" {
    command = <<-EOT
      KUBECONFIG=${var.kubeconfig_path} kubectl apply --server-side --force-conflicts -f "${path.module}/bootstrap/manifests/applications-argoproj-io.yaml" --field-manager=terraform --validate=false 2>/dev/null || true
      KUBECONFIG=${var.kubeconfig_path} kubectl apply --server-side --force-conflicts -f "${path.module}/bootstrap/manifests/applicationsets-argoproj-io.yaml" --field-manager=terraform --validate=false 2>/dev/null || true
      KUBECONFIG=${var.kubeconfig_path} kubectl apply --server-side --force-conflicts -f "${path.module}/bootstrap/manifests/appprojects-argoproj-io.yaml" --field-manager=terraform --validate=false 2>/dev/null || true
    EOT
  }

  depends_on = [kubernetes_namespace.argocd, var.cilium_module]
}

# ----------------------------------------------------------------------------
# 1b. PRE-DESTROY CLEANUP
# ----------------------------------------------------------------------------
# This resource ensures proper cleanup order during destroy:
# 1. Delete ArgoCD Applications (with finalizers)
# 2. Delete ArgoCD CRDs
# 3. Wait for namespace to be empty
# This prevents namespace stuck in "Terminating" state.

resource "null_resource" "argocd_pre_destroy_cleanup" {
  count = var.bootstrap_seed_enabled ? 1 : 0

  # Triggers ensure this resource is recreated when critical components change
  triggers = {
    kubeconfig_path = var.kubeconfig_path
    namespace       = var.namespace
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail

      KUBECONFIG="${self.triggers.kubeconfig_path}"
      NAMESPACE="${self.triggers.namespace}"

      apps() {
        kubectl --kubeconfig "$KUBECONFIG" get applications.argoproj.io \
          -n "$NAMESPACE" -o name 2>/dev/null || true
      }

      terminating_apps() {
        kubectl --kubeconfig "$KUBECONFIG" get applications.argoproj.io \
          -n "$NAMESPACE" -o json 2>/dev/null | \
          jq -r '.items[] | select(.metadata.deletionTimestamp != null) | .metadata.name' || true
      }

      release_terminating_app_finalizers() {
        while IFS= read -r app; do
          [ -z "$app" ] && continue
          if ! kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" patch \
            applications.argoproj.io "$app" --type=merge -p '{"metadata":{"finalizers":[]}}'; then
            # An Application can disappear after enumeration. Treat only that
            # deletion race as completion; surface every other patch failure.
            kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" get applications.argoproj.io "$app" >/dev/null 2>&1 || continue
            return 1
          fi
        done < <(terminating_apps)
      }

      terminating_challenges() {
        kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" get challenges.acme.cert-manager.io -o json 2>/dev/null | \
          jq -r '.items[] | select(.metadata.deletionTimestamp != null) | select(.metadata.finalizers == ["finalizer.acme.cert-manager.io"]) | .metadata.name' || true
      }

      release_terminating_challenge_finalizers() {
        while IFS= read -r challenge; do
          [ -z "$challenge" ] || kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" patch \
            challenges.acme.cert-manager.io "$challenge" --type=merge -p '{"metadata":{"finalizers":[]}}'
        done < <(terminating_challenges)
      }

      release_orphaned_acme_apiservice() {
        local api_service="v1alpha1.acme.truxonline.com"
        local service_namespace="cert-manager"
        local service_name="core-cert-manager-webhook-gandi"
        local actual
        actual=$(kubectl --kubeconfig "$KUBECONFIG" get apiservice "$api_service" -o json 2>/dev/null | \
          jq -r '.spec.service.namespace + "/" + .spec.service.name' || true)
        [ "$actual" = "$service_namespace/$service_name" ] || return 0
        kubectl --kubeconfig "$KUBECONFIG" -n "$service_namespace" get service "$service_name" >/dev/null 2>&1 && return 0
        echo "Releasing orphaned ACME APIService $api_service..."
        kubectl --kubeconfig "$KUBECONFIG" delete apiservice "$api_service" --ignore-not-found=true
      }

      release_orphaned_keda_external_metrics_apiservice() {
        # KEDA's external metrics APIService remains registered after its
        # Application and backing Service are gone, which blocks namespace
        # discovery. Release only that orphaned controller API endpoint.
        local api_service="v1beta1.external.metrics.k8s.io"
        local service_namespace="keda"
        local service_name="keda-operator-metrics-apiserver"
        local actual
        actual=$(kubectl --kubeconfig "$KUBECONFIG" get apiservice "$api_service" -o json 2>/dev/null | \
          jq -r '.spec.service.namespace + "/" + .spec.service.name' || true)
        [ "$actual" = "$service_namespace/$service_name" ] || return 0
        kubectl --kubeconfig "$KUBECONFIG" -n "$service_namespace" get service "$service_name" >/dev/null 2>&1 && return 0
        echo "Releasing orphaned KEDA external metrics APIService $api_service..."
        kubectl --kubeconfig "$KUBECONFIG" delete apiservice "$api_service" --ignore-not-found=true
      }

      echo "=== ArgoCD Pre-Destroy Cleanup Started ==="
      if ! kubectl --kubeconfig "$KUBECONFIG" get --raw=/readyz >/dev/null 2>&1; then
        echo "Kubernetes API unavailable; skipping Argo pre-destroy cleanup."
        exit 0
      fi
      # Terraform owns the Argo bootstrap boundary, never domain resources.
      # Request deletion before touching Application finalizers: Argo may add its
      # resources finalizer while deletion is underway. Only release finalizers
      # from Application CRs that Kubernetes has already marked for deletion.
      echo "Step 1/3: Requesting Argo Application deletion..."
      kubectl --kubeconfig "$KUBECONFIG" delete applications.argoproj.io --all -n "$NAMESPACE" --wait=false --ignore-not-found=true

      echo "Step 2/3: Releasing finalizers from terminating Argo Applications..."
      for _ in $(seq 1 90); do
        release_terminating_app_finalizers
        [ -z "$(apps)" ] && break
        sleep 2
      done
      [ -z "$(apps)" ] || { echo "ERROR: Argo Application CRs remain after bounded finalizer cleanup" >&2; apps >&2; exit 1; }

      # Argo Application finalizers can start the final cert-manager prune.
      # Keep releasing only the known ACME finalizer until it is gone, before
      # Terraform starts namespace deletion.
      echo "Step 2c/3: Draining post-Application ACME Challenge finalizers..."
      for _ in $(seq 1 60); do
        release_terminating_challenge_finalizers
        release_orphaned_acme_apiservice
        release_orphaned_keda_external_metrics_apiservice
        [ -z "$(terminating_challenges)" ] && break
        sleep 2
      done
      [ -z "$(terminating_challenges)" ] || {
        echo "ERROR: terminating ACME Challenges remain after bounded cleanup:" >&2
        terminating_challenges >&2
        exit 1
      }

      echo "Step 3/3: Verifying that no Argo Applications remain..."
      for _ in $(seq 1 60); do
        [ -z "$(apps)" ] && break
        sleep 2
      done
      [ -z "$(apps)" ] || {
        echo "ERROR: Argo Applications remain after bounded cleanup:" >&2
        apps >&2
        exit 1
      }

      # Do not delete Application CRDs here. Terraform's normal dependency
      # teardown removes them only after their instances have gone.
      echo "=== ArgoCD Pre-Destroy Cleanup Completed ==="
    EOT
  }

  # This resource must be destroyed AFTER all ArgoCD resources are destroyed
  # but BEFORE the CRDs and namespace are destroyed
  depends_on = [
    kubectl_manifest.argocd_root_app,
    kubectl_manifest.argocd_params_bootstrap,
    kubectl_manifest.argocd_core
  ]
}

# ----------------------------------------------------------------------------
# 2. CORE ENGINE (SEED)
# ----------------------------------------------------------------------------
# Apply the monolith v3.3.0 manifest provided in the bootstrap directory.
resource "kubectl_manifest" "argocd_core" {
  for_each  = var.bootstrap_seed_enabled ? toset(local.argocd_manifests) : toset([])
  yaml_body = file("${path.module}/bootstrap/manifests/${each.value}")

  # Use server-side apply to take ownership from Helm without conflicts
  server_side_apply = true
  force_conflicts   = true

  # CRITICAL: We ignore subsequent changes to let ArgoCD manage itself via GitOps.
  # Terraform is only responsible for the INITIAL installation of the engine.
  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    kubernetes_namespace.argocd,
    null_resource.argocd_crds,
    var.cilium_module
  ]
}

# ArgoCD Server Service (templated with environment-specific IP)
resource "kubectl_manifest" "argocd_server_service" {
  count     = var.bootstrap_seed_enabled ? 1 : 0
  yaml_body = local.argocd_server_service

  # Use server-side apply to take ownership from Helm without conflicts
  server_side_apply = true
  force_conflicts   = true

  # CRITICAL: We ignore subsequent changes to let ArgoCD manage itself via GitOps.
  # Terraform is only responsible for the INITIAL installation of the engine.
  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    kubernetes_namespace.argocd,
    null_resource.argocd_crds,
    var.cilium_module
  ]
}

# ----------------------------------------------------------------------------
# 2. INITIAL CONFIGURATION (INSECURE / NO-AUTH)
# ----------------------------------------------------------------------------
# To ensure immediate access after the bootstrap, we inject the insecure/no-auth
# settings directly into the ConfigMap. This overrides any default from the manifest.

resource "kubectl_manifest" "argocd_params_bootstrap" {
  count     = var.bootstrap_seed_enabled ? 1 : 0
  yaml_body = <<-EOF
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: argocd-cmd-params-cm
      namespace: ${var.namespace}
      labels:
        app.kubernetes.io/name: argocd-cmd-params-cm
        app.kubernetes.io/part-of: argocd
        managed-by: terraform
    data:
      server.insecure: "${var.argocd_config.insecure ? "true" : "false"}"
      server.disable.auth: "${var.argocd_config.disable_auth ? "true" : "false"}"
  EOF

  # ArgoCD owns this ConfigMap after the initial seed.
  lifecycle {
    ignore_changes = all
  }

  # Ensure the ConfigMap exists before we try to patch it or rely on it
  depends_on = [null_resource.argocd_crds, kubectl_manifest.argocd_core]
}

# ----------------------------------------------------------------------------
# 2b. ANONYMOUS ADMIN ACCESS (OPTIONAL)
# ----------------------------------------------------------------------------
# When anonymous_enabled=true, configure ArgoCD for no-auth admin access
# This requires both argocd-cm and argocd-rbac-cm to be configured

resource "kubectl_manifest" "argocd_cm_anonymous" {
  count = var.bootstrap_seed_enabled && var.argocd_config.anonymous_enabled ? 1 : 0

  yaml_body = <<-EOF
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: argocd-cm
      namespace: ${var.namespace}
      labels:
        app.kubernetes.io/name: argocd-cm
        app.kubernetes.io/part-of: argocd
    data:
      users.anonymous.enabled: "true"
  EOF

  # ArgoCD owns this ConfigMap after the initial seed.
  lifecycle {
    ignore_changes = all
  }

  depends_on = [kubectl_manifest.argocd_core]
}

resource "kubectl_manifest" "argocd_rbac_cm_anonymous" {
  count = var.bootstrap_seed_enabled && var.argocd_config.anonymous_enabled ? 1 : 0

  yaml_body = <<-EOF
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: argocd-rbac-cm
      namespace: ${var.namespace}
      labels:
        app.kubernetes.io/name: argocd-rbac-cm
        app.kubernetes.io/part-of: argocd
    data:
      policy.default: role:admin
      policy.csv: ""
  EOF

  # ArgoCD owns this ConfigMap after the initial seed.
  lifecycle {
    ignore_changes = all
  }

  depends_on = [kubectl_manifest.argocd_core]
}

# ----------------------------------------------------------------------------
# 3. ROOT APPLICATION (ACTIVATION)
# ----------------------------------------------------------------------------
# This creates the Application named 'vixens-app-of-apps'.
# It points ArgoCD to Git for full self-management.

resource "kubectl_manifest" "argocd_root_app" {
  count = var.bootstrap_seed_enabled ? 1 : 0
  yaml_body = templatefile(var.root_app_template_path, {
    environment     = var.environment
    repo_url        = var.git_repository_url
    target_revision = var.git_branch
    overlay_path    = "argocd/overlays/${var.environment}"
    self_heal       = var.argocd_config.self_heal
  })

  # The app-of-apps becomes self-managed through GitOps after bootstrap.
  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    null_resource.argocd_crds,
    kubectl_manifest.argocd_params_bootstrap,
    kubernetes_secret_v1.openbao_token
  ]
}
