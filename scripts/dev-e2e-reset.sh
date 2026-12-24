#!/usr/bin/env bash
# Bounded Vixens DEV E2E reset. Run on Grenat only.
set -euo pipefail

ROOT=/home/electra/projects/terravixens/terraform/environments/dev
RUNTIME="$ROOT/runtime"
ENV_FILE=/home/electra/.secrets/vixens-dev/proxmox-env.sh
EXPECTED_API=https://192.168.208.221:6443
EXPECTED_PVE=https://192.168.199.252:8006/api2/json
PVE_NODE=proxmox
ALLOWED_VM_IDS=(9201 9202 9203)
EXECUTE=false

usage() {
  cat <<'EOF'
Usage: scripts/dev-e2e-reset.sh [--execute]

Without --execute, discover and report the selected lifecycle path only.
With --execute, perform the selected bounded DEV reset and fresh Terraform apply.

The API-down recovery path requires PROXMOX_VE_API_TOKEN and PROXMOX_CA_CERT_FILE
from the protected runner environment. It never disables TLS validation and it
only permits VM IDs 9201, 9202 and 9203 on Proxmox node "proxmox".
EOF
}
[[ ${1:-} == --execute ]] && EXECUTE=true || { [[ $# -eq 0 ]] || { usage >&2; exit 64; }; }

mkdir -p "$RUNTIME"
exec 9>"$RUNTIME/e2e-reset.lock"
flock -n 9 || { echo "another DEV E2E runner is active" >&2; exit 75; }
LOG="$RUNTIME/e2e-reset.log"
STATUS="$RUNTIME/e2e-reset.status"
PLAN="$RUNTIME/e2e-reset.tfplan"
SUMMARY="$RUNTIME/e2e-reset.summary.json"
rm -f "$STATUS" "$PLAN" "$SUMMARY"

finish() {
  rc=$?
  printf 'exit_code=%s finished_at=%s\n' "$rc" "$(date -u +%FT%TZ)" >"$STATUS"
  exit "$rc"
}
trap finish EXIT

cd "$ROOT"
test "$(git branch --show-current)" = main || { echo "runner requires main" >&2; exit 65; }
test -f dev.tfvars || { echo "missing protected dev.tfvars" >&2; exit 66; }
test -f "$ENV_FILE" || { echo "missing protected Proxmox environment" >&2; exit 66; }
source "$ENV_FILE"

server=$(kubectl --kubeconfig runtime/kubeconfig config view --minify -o json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["clusters"][0]["cluster"]["server"])' 2>/dev/null || true)
api=down
if [[ "$server" == "$EXPECTED_API" ]] && kubectl --kubeconfig runtime/kubeconfig get --raw=/readyz >/dev/null 2>&1; then
  api=up
fi
printf 'api=%s endpoint=%s execute=%s\n' "$api" "${server:-unavailable}" "$EXECUTE" | tee "$LOG"

normal_destroy() {
  terraform init -input=false
  terraform validate
  terraform plan -destroy -refresh=true -lock=true -input=false -var-file=dev.tfvars -out="$PLAN"
  chmod 0600 "$PLAN"
  terraform show -json "$PLAN" | python3 -c '
import json,sys
x=json.load(sys.stdin); c=x.get("resource_changes",[])
v=[r["address"] for r in c if r.get("type")=="proxmox_virtual_environment_vm" and r.get("change",{}).get("actions")==["delete"]]
bad=[a for a in v if a not in ("proxmox_virtual_environment_vm.talos_control_plane[\"cp1\"]","proxmox_virtual_environment_vm.talos_worker[\"worker1\"]","proxmox_virtual_environment_vm.talos_worker[\"worker2\"]")]
print(json.dumps({"path":"normal-api-up","vm_deletes":v,"unexpected_vm_deletes":bad},sort_keys=True)); sys.exit(0 if len(v)==3 and not bad else 41)
' >"$SUMMARY"
  cat "$SUMMARY"
  "$EXECUTE" || return 0
  terraform apply -input=false "$PLAN"
  test -z "$(terraform state list)"
  rm -rf .terraform
  rm -f runtime/kubeconfig runtime/talosconfig runtime/*.tfplan
  terraform init -input=false
  terraform validate
  terraform plan -refresh=true -lock=true -input=false -var-file=dev.tfvars -out="$PLAN"
  chmod 0600 "$PLAN"
  terraform show -json "$PLAN" | python3 -c '
import json,sys
x=json.load(sys.stdin); c=x.get("resource_changes",[])
v=[r["address"] for r in c if r.get("type")=="proxmox_virtual_environment_vm" and r.get("change",{}).get("actions")==["create"]]
print(json.dumps({"path":"normal-api-up-rebuild","vm_creates":v},sort_keys=True)); sys.exit(0 if len(v)==3 else 42)
' >"$SUMMARY"
  cat "$SUMMARY"
  terraform apply -input=false "$PLAN"
}

pve() {
  curl --fail --silent --show-error --cacert "$PROXMOX_CA_CERT_FILE" \
    -H "Authorization: PVEAPIToken=$PROXMOX_VE_API_TOKEN" "$@"
}
wait_task() {
  local upid=$1 status
  for _ in $(seq 1 90); do
    sleep 2
    status=$(pve "$EXPECTED_PVE/nodes/$PVE_NODE/tasks/$upid/status" | python3 -c 'import json,sys; x=json.load(sys.stdin)["data"]; print(x.get("status",""),x.get("exitstatus",""))')
    [[ "$status" == "stopped OK" ]] && return 0
    [[ "$status" == stopped* ]] && { echo "Proxmox task failed: $status" >&2; return 1; }
  done
  echo "Proxmox task timeout: $upid" >&2; return 1
}
recovery_destroy() {
  [[ -n ${PROXMOX_VE_API_TOKEN:-} && -r ${PROXMOX_CA_CERT_FILE:-} ]] || { echo "recovery requires token and pinned Proxmox CA file" >&2; exit 67; }
  local present=0 id code upid
  for id in "${ALLOWED_VM_IDS[@]}"; do
    code=$(pve -o /dev/null -w '%{http_code}' "$EXPECTED_PVE/nodes/$PVE_NODE/qemu/$id/status/current" || true)
    case "$code" in 200) ((present+=1));; 404);; *) echo "unexpected VM probe result for $id: $code" >&2; exit 68;; esac
  done
  printf 'recovery_vm_present=%s/3\n' "$present" | tee -a "$LOG"
  [[ $present == 0 || $present == 3 ]] || { echo "hybrid VM state; refusing recovery" >&2; exit 69; }
  [[ $present == 3 ]] || { echo "all bounded VM absent; recovery may only relinquish local state"; }
  "$EXECUTE" || return 0
  if [[ $present == 3 ]]; then
    for id in "${ALLOWED_VM_IDS[@]}"; do
      upid=$(pve -X POST "$EXPECTED_PVE/nodes/$PVE_NODE/qemu/$id/status/stop" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"])' || true)
      [[ -z $upid ]] || wait_task "$upid"
      upid=$(pve -X DELETE "$EXPECTED_PVE/nodes/$PVE_NODE/qemu/$id" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"])')
      wait_task "$upid"
    done
  fi
  for id in "${ALLOWED_VM_IDS[@]}"; do
    code=$(pve -o /dev/null -w '%{http_code}' "$EXPECTED_PVE/nodes/$PVE_NODE/qemu/$id/status/current" || true)
    [[ "$code" == 404 ]] || { echo "VM $id still exists; state retained" >&2; exit 70; }
  done
  rm -rf .terraform
  rm -f state/terraform.tfstate state/terraform.tfstate.backup runtime/kubeconfig runtime/talosconfig runtime/*.tfplan
  terraform init -input=false
  terraform validate
  terraform plan -refresh=true -lock=true -input=false -var-file=dev.tfvars -out="$PLAN"
  chmod 0600 "$PLAN"
  terraform show -json "$PLAN" | python3 -c '
import json,sys
x=json.load(sys.stdin); c=x.get("resource_changes",[])
v=[r["address"] for r in c if r.get("type")=="proxmox_virtual_environment_vm" and r.get("change",{}).get("actions")==["create"]]
print(json.dumps({"path":"recovery-api-down","vm_creates":v},sort_keys=True)); sys.exit(0 if len(v)==3 else 42)
' >"$SUMMARY"
  cat "$SUMMARY"
  terraform apply -input=false "$PLAN"
}

if [[ "$api" == up ]]; then
  normal_destroy
else
  recovery_destroy
fi
