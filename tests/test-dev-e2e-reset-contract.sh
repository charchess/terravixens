#!/usr/bin/env bash
set -euo pipefail
script=${1:-scripts/dev-e2e-reset.sh}
[[ -f "$script" ]]
for var in VIXENS_DEV_KUBERNETES_API_ENDPOINT PROXMOX_VE_ENDPOINT PROXMOX_VE_NODE VIXENS_DEV_VM_IDS PROXMOX_CA_CERT_FILE; do
  grep -Fq "$var" "$script"
done
! grep -Eq 'curl .* -k|curl .*--insecure' "$script"
grep -Fq 'private DEV VM boundary must contain exactly three IDs' "$script"
grep -Fq 'hybrid VM state; refusing recovery' "$script"
grep -Fq 'VM $id still exists; state retained' "$script"
grep -Fq 'vm_presence()' "$script"
grep -Fq "Configuration file 'nodes/\$PROXMOX_VE_NODE/qemu-server/\$id.conf' does not exist" "$script"
! grep -Fq '[[ "$code" == 404 ]]' "$script"
grep -Fq 'recovery-api-down' "$script"
grep -Fq 'normal-api-up-rebuild' "$script"
[[ $(grep -Fc 'terraform apply -input=false "$PLAN"' "$script") -eq 3 ]]
grep -Fq 'test -z "$(terraform state list)"' "$script"
! grep -Eq '192\.168\.|920[0-9]|EXPECTED_PVE|EXPECTED_API|PVE_NODE=' "$script"
