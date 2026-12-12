#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# Talos upgrade-k8s reconciles bootstrap manifests. Runtime CoreDNS is owned by
# ArgoCD, so Talos CoreDNS must be disabled in every rendered MachineConfig
# before an operator executes the separately-reviewed Kubernetes upgrade.
if grep -RIn --exclude-dir=.terraform 'upgrade-k8s' "$repo_root/terraform" "$repo_root/scripts"; then
  fail 'Terraform source still contains an unsafe talosctl upgrade-k8s path'
fi
if grep -RIn --exclude-dir=.git --exclude-dir=.terraform 'kubernetes_rollout_enabled' "$repo_root/terraform"; then
  fail 'deprecated Kubernetes rollout switch is still wired into Terraform'
fi
if [[ $(grep -RIn --include='*.tf' 'coreDNS[[:space:]]*=[[:space:]]*{[[:space:]]*disabled[[:space:]]*=[[:space:]]*true[[:space:]]*}' "$repo_root/terraform/modules/talos" | wc -l) -lt 2 ]]; then
  fail 'Talos CoreDNS is not disabled for both control-plane and worker MachineConfigs'
fi

echo 'PASS: Terraform cannot replay Talos CoreDNS and cannot run upgrade-k8s'
