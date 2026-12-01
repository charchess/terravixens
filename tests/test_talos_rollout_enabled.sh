#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

# The canonical dev root uses its isolated talos-proxmox module and has no
# rollout implementation; production keeps the generic rollout explicitly off.
! grep -R -Fq 'talos_rollout' "$root/terraform/environments/dev" --include='*.tf'
grep -A4 'variable "talos_rollout_enabled"' "$root/terraform/environments/prod/variables.tf" | grep -Fq 'default     = false'

echo "PASS: Talos rollout is absent from isolated dev and opt-in in production"
