#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_file="$repo_root/terraform/modules/argocd/main.tf"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

for expected in \
  'release_external_secrets_admission_webhooks() {' \
  'local service_namespace="external-secrets"' \
  'local service_name="external-secrets-webhook"' \
  'validatingwebhookconfigurations mutatingwebhookconfigurations' \
  '.clientConfig.service.namespace == $ns and .clientConfig.service.name == $name' \
  'release_external_secrets_admission_webhooks'; do
  grep -Fq "$expected" "$source_file" || fail "missing bounded ESO teardown contract: $expected"
done

release_line=$(grep -nF '      release_external_secrets_admission_webhooks' "$source_file" | head -n1 | cut -d: -f1)
delete_line=$(grep -nF '      kubectl --kubeconfig "$KUBECONFIG" delete applications.argoproj.io' "$source_file" | head -n1 | cut -d: -f1)
[ -n "$release_line" ] || fail 'missing ESO webhook release invocation'
[ -n "$delete_line" ] || fail 'missing Argo Application deletion request'
[ "$release_line" -lt "$delete_line" ] || fail 'ESO admission webhooks must be released before Argo prunes ExternalSecrets'

echo 'PASS: Argo teardown releases bounded ESO admission webhooks before prune'
