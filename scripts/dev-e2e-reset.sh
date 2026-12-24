#!/usr/bin/env bash
# Bounded Vixens DEV E2E reset. Run on Grenat only.
set -euo pipefail

ROOT=/home/electra/projects/terravixens/terraform/environments/dev
RUNTIME="$ROOT/runtime"
ENV_FILE=/home/electra/.secrets/vixens-dev/proxmox-env.sh
EXECUTE=false

usage() {
  cat <<'EOF'
Usage: scripts/dev-e2e-reset.sh [--execute]

Without --execute, discover and report the selected lifecycle path only.
With --execute, perform the selected bounded DEV reset and fresh Terraform apply.

The API-down recovery path requires PROXMOX_VE_API_TOKEN and PROXMOX_CA_CERT_FILE
plus the private runtime boundary variables. It never disables TLS validation and
only permits the VM IDs supplied by the protected runner custody.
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
: "${VIXENS_DEV_KUBERNETES_API_ENDPOINT:?missing private DEV API endpoint}"
: "${PROXMOX_VE_ENDPOINT:?missing private Proxmox endpoint}"
: "${PROXMOX_VE_NODE:?missing private Proxmox node}"
: "${VIXENS_DEV_VM_IDS:?missing private DEV VM IDs}"
IFS=, read -r -a ALLOWED_VM_IDS <<<"$VIXENS_DEV_VM_IDS"
[[ ${#ALLOWED_VM_IDS[@]} -eq 3 ]] || { echo "private DEV VM boundary must contain exactly three IDs" >&2; exit 67; }
for vm_id in "${ALLOWED_VM_IDS[@]}"; do
  [[ $vm_id =~ ^[0-9]+$ ]] || { echo "private DEV VM boundary contains a non-numeric ID" >&2; exit 67; }
done

server=$(kubectl --kubeconfig runtime/kubeconfig config view --minify -o json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["clusters"][0]["cluster"]["server"])' 2>/dev/null || true)
api=down
if [[ "$server" == "$VIXENS_DEV_KUBERNETES_API_ENDPOINT" ]] && kubectl --kubeconfig runtime/kubeconfig get --raw=/readyz >/dev/null 2>&1; then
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
    status=$(pve "$PROXMOX_VE_ENDPOINT/nodes/$PROXMOX_VE_NODE/tasks/$upid/status" | python3 -c 'import json,sys; x=json.load(sys.stdin)["data"]; print(x.get("status",""),x.get("exitstatus",""))')
    [[ "$status" == "stopped OK" ]] && return 0
    [[ "$status" == stopped* ]] && { echo "Proxmox task failed: $status" >&2; return 1; }
  done
  echo "Proxmox task timeout: $upid" >&2; return 1
}
vm_presence() {
  local id=$1 response code message
  response=$(mktemp "$RUNTIME/.pve-vm-probe.XXXXXX")
  code=$(curl --silent --show-error --cacert "$PROXMOX_CA_CERT_FILE" -o "$response" -w '%{http_code}' \
    -H "Authorization: PVEAPIToken=$PROXMOX_VE_API_TOKEN" \
    "$PROXMOX_VE_ENDPOINT/nodes/$PROXMOX_VE_NODE/qemu/$id/status/current" || true)
  message=$(python3 - "$response" <<'PY'
import json,sys
try:
 print(json.load(open(sys.argv[1])).get("message", ""))
except Exception:
 pass
PY
)
  rm -f "$response"
  case "$code" in
    200) echo present ;;
    404) echo absent ;;
    500)
      [[ "$message" == "Configuration file 'nodes/$PROXMOX_VE_NODE/qemu-server/$id.conf' does not exist" ]] && echo absent || {
        echo "unexpected Proxmox VM probe failure for $id" >&2; return 1;
      }
      ;;
    *) echo "unexpected Proxmox VM probe HTTP status for $id: $code" >&2; return 1 ;;
  esac
}
recovery_destroy() {
  [[ -n ${PROXMOX_VE_API_TOKEN:-} && -r ${PROXMOX_CA_CERT_FILE:-} ]] || { echo "recovery requires token and pinned Proxmox CA file" >&2; exit 67; }
  local present=0 id state upid
  for id in "${ALLOWED_VM_IDS[@]}"; do
    state=$(vm_presence "$id") || exit 68
    [[ "$state" == present ]] && ((present+=1))
  done
  printf 'recovery_vm_present=%s/3\n' "$present" | tee -a "$LOG"
  [[ $present == 0 || $present == 3 ]] || { echo "hybrid VM state; refusing recovery" >&2; exit 69; }
  [[ $present == 3 ]] || { echo "all bounded VM absent; recovery may only relinquish local state"; }
  "$EXECUTE" || return 0
  if [[ $present == 3 ]]; then
    for id in "${ALLOWED_VM_IDS[@]}"; do
      upid=$(pve -X POST "$PROXMOX_VE_ENDPOINT/nodes/$PROXMOX_VE_NODE/qemu/$id/status/stop" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"])' || true)
      [[ -z $upid ]] || wait_task "$upid"
      upid=$(pve -X DELETE "$PROXMOX_VE_ENDPOINT/nodes/$PROXMOX_VE_NODE/qemu/$id" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"])')
      wait_task "$upid"
    done
  fi
  for id in "${ALLOWED_VM_IDS[@]}"; do
    state=$(vm_presence "$id") || exit 70
    [[ "$state" == absent ]] || { echo "VM $id still exists; state retained" >&2; exit 70; }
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

"$ROOT/../../../scripts/dev-rwx-smoke.sh"
