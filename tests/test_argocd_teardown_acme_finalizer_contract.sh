#!/usr/bin/env bash
# Contract: ACME finalizers are released only after deletion begins and before
# Terraform is allowed to enter namespace destruction.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
FILE="$ROOT/terraform/modules/argocd/main.tf"
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
line() { grep -nF -- "$1" "$FILE" | head -n1 | cut -d: -f1; }

for required in \
  'terminating_challenges() {' \
  'select(.metadata.deletionTimestamp != null)' \
  'select(.metadata.finalizers == ["finalizer.acme.cert-manager.io"])' \
  'release_terminating_challenge_finalizers() {' \
  'release_orphaned_acme_apiservice() {' \
  'local api_service="v1alpha1.acme.truxonline.com"' \
  'local service_namespace="cert-manager"' \
  'local service_name="core-cert-manager-webhook-gandi"' \
  'kubectl --kubeconfig "$KUBECONFIG" delete apiservice "$api_service" --ignore-not-found=true' \
  'Step 2/3: Releasing finalizers from terminating Argo Applications...' \
  'Step 2c/3: Draining post-Application ACME Challenge finalizers...' \
  'ERROR: terminating ACME Challenges remain after bounded cleanup:'; do
  grep -Fq -- "$required" "$FILE" || fail "missing $required"
done

terminating_challenges_line=$(line 'terminating_challenges() {')
delete_line=$(line 'delete applications.argoproj.io')
terminating_apps_line=$(line 'terminating_apps() {')
release_apps_line=$(line 'release_terminating_app_finalizers() {')
release_apps_call_line=$(grep -nF '        release_terminating_app_finalizers' "$FILE" | head -n1 | cut -d: -f1)
[ -n "$terminating_apps_line" ] || fail 'missing terminating Application selector'
[ -n "$release_apps_line" ] || fail 'missing terminating Application finalizer release helper'
[ -n "$release_apps_call_line" ] || fail 'missing bounded terminating Application finalizer release invocation'
[ "$delete_line" -lt "$release_apps_call_line" ] || fail 'Application deletion must precede finalizer release'
[ "$release_apps_call_line" -lt "$(line 'Step 2c/3: Draining post-Application ACME Challenge finalizers...')" ] || fail 'Application finalizer release must finish before ACME cleanup'
sed -n "${terminating_apps_line},$((terminating_challenges_line - 1))p" "$FILE" | grep -Fq 'applications.argoproj.io' || fail 'Application finalizer selector must target Application CRs'
sed -n "${terminating_apps_line},$((terminating_challenges_line - 1))p" "$FILE" | grep -Fq 'select(.metadata.deletionTimestamp != null)' || fail 'Application finalizer selector must require deletionTimestamp'
app_release_block=$(sed -n "${release_apps_line},$((terminating_challenges_line - 1))p" "$FILE")
printf '%s\n' "$app_release_block" | grep -Fq 'if ! kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" patch' || fail 'Application finalizer patch must handle a deletion race'
printf '%s\n' "$app_release_block" | grep -Fq 'kubectl --kubeconfig "$KUBECONFIG" -n "$NAMESPACE" get applications.argoproj.io "$app" >/dev/null 2>&1 || continue' || fail 'Application finalizer race handling must recheck only the same Application'
printf '%s\n' "$app_release_block" | grep -Fq 'return 1' || fail 'Application finalizer patch errors must remain fatal when the Application exists'
if sed -n "1,$((delete_line - 1))p" "$FILE" | grep -Eq '^        release_terminating_app_finalizers$'; then
  fail 'no pre-deletion Application finalizer release is allowed'
fi
release_line=$(grep -nF '        release_terminating_challenge_finalizers' "$FILE" | head -n1 | cut -d: -f1)
cleanup_complete_line=$(line '=== ArgoCD Pre-Destroy Cleanup Completed ===')
[ -n "$release_line" ] || fail 'missing post-deletion ACME release invocation'
[ "$delete_line" -lt "$release_line" ] || fail 'ACME release must follow Application deletion request'
[ "$release_line" -lt "$cleanup_complete_line" ] || fail 'ACME release must complete before Terraform may destroy namespaces'

if sed -n "$delete_line,$((release_line - 1))p" "$FILE" | grep -Fq 'patch \\' ; then
  fail 'no pre-deletion Challenge finalizer patch is allowed'
fi
api_release_line=$(grep -nF '        release_orphaned_acme_apiservice' "$FILE" | head -n1 | cut -d: -f1)
[ -n "$api_release_line" ] || fail 'missing post-deletion ACME APIService release invocation'
[ "$delete_line" -lt "$api_release_line" ] || fail 'APIService release must follow Application deletion request'
[ "$api_release_line" -lt "$cleanup_complete_line" ] || fail 'APIService release must complete before Terraform may destroy namespaces'
printf 'PASS: Argo teardown drains delayed ACME Challenge finalizers\n'