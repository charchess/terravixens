#!/usr/bin/env bash
set -euo pipefail
script=${1:-scripts/dev-e2e-reset.sh}
[[ -f "$script" ]]
grep -Fq 'EXPECTED_API=https://192.168.208.221:6443' "$script"
grep -Fq 'ALLOWED_VM_IDS=(9201 9202 9203)' "$script"
grep -Fq 'PROXMOX_CA_CERT_FILE' "$script"
grep -Fq -- '--cacert "$PROXMOX_CA_CERT_FILE"' "$script"
! grep -Eq 'curl .* -k|curl .*--insecure' "$script"
grep -Fq 'hybrid VM state; refusing recovery' "$script"
grep -Fq 'VM $id still exists; state retained' "$script"
grep -Fq 'recovery-api-down' "$script"
grep -Fq 'normal-api-up' "$script"
grep -Fq 'normal-api-up-rebuild' "$script"
[[ $(grep -Fc 'terraform apply -input=false "$PLAN"' "$script") -eq 3 ]]
grep -Fq 'test -z "$(terraform state list)"' "$script"
! grep -Fq '9200' "$script"
