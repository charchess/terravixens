#!/usr/bin/env bash
set -euo pipefail
script=${1:-scripts/dev-rwx-smoke.sh}
[[ -f "$script" ]]
for token in 'storage-rwx-delete' 'ReadWriteMany' 'core-truenas-dev-csi' 'vixens-e2e-rwx-smoke' 'delete namespace' 'get pv'; do
  grep -Fq "$token" "$script"
done
! grep -Eq 'curl .* -k|curl .*--insecure|kubectl .*apply.*prod' "$script"
