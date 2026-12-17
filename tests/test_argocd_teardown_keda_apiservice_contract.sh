#!/usr/bin/env bash
# Contract: the orphaned KEDA external-metrics APIService is released only after
# Argo Application deletion has started and before Terraform can delete namespaces.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
FILE="$ROOT/terraform/modules/argocd/main.tf"
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
line() { grep -nF -- "$1" "$FILE" | head -n1 | cut -d: -f1; }

for required in \
  'release_orphaned_keda_external_metrics_apiservice() {' \
  'local api_service="v1beta1.external.metrics.k8s.io"' \
  'local service_namespace="keda"' \
  'local service_name="keda-operator-metrics-apiserver"' \
  '[ "$actual" = "$service_namespace/$service_name" ] || return 0' \
  'kubectl --kubeconfig "$KUBECONFIG" -n "$service_namespace" get service "$service_name" >/dev/null 2>&1 && return 0' \
  'kubectl --kubeconfig "$KUBECONFIG" delete apiservice "$api_service" --ignore-not-found=true' \
  'release_orphaned_keda_external_metrics_apiservice'; do
  grep -Fq -- "$required" "$FILE" || fail "missing KEDA teardown contract: $required"
done

delete_line=$(line 'delete applications.argoproj.io')
release_line=$(grep -nF '        release_orphaned_keda_external_metrics_apiservice' "$FILE" | head -n1 | cut -d: -f1)
cleanup_complete_line=$(line '=== ArgoCD Pre-Destroy Cleanup Completed ===')
[ -n "$delete_line" ] || fail 'missing Argo Application deletion request'
[ -n "$release_line" ] || fail 'missing KEDA APIService release invocation'
[ "$delete_line" -lt "$release_line" ] || fail 'KEDA APIService release must follow Application deletion request'
[ "$release_line" -lt "$cleanup_complete_line" ] || fail 'KEDA APIService release must finish before namespace destruction'
printf 'PASS: Argo teardown releases orphaned KEDA external metrics APIService\n'
