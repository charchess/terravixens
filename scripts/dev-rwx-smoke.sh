#!/usr/bin/env bash
# Ephemeral RWX integration fixture. Run on Grenat only.
set -euo pipefail
ROOT=/home/electra/projects/terravixens/terraform/environments/dev
KUBECONFIG=${KUBECONFIG:-$ROOT/runtime/kubeconfig}
NAMESPACE=vixens-e2e-rwx-smoke
PVC=rwx-smoke
WRITER=rwx-writer
READER=rwx-reader
PV=
created=false

cleanup() {
  rc=$?
  if $created; then
    kubectl --kubeconfig "$KUBECONFIG" delete namespace "$NAMESPACE" --wait=true --timeout=180s >/dev/null 2>&1 || rc=1
    if [[ -n $PV ]]; then
      for _ in $(seq 1 60); do
        kubectl --kubeconfig "$KUBECONFIG" get pv "$PV" >/dev/null 2>&1 || { PV=; break; }
        sleep 2
      done
      [[ -z $PV ]] || rc=1
    fi
  fi
  exit "$rc"
}
trap cleanup EXIT

server=$(kubectl --kubeconfig "$KUBECONFIG" config view --minify -o json | python3 -c 'import json,sys;print(json.load(sys.stdin)["clusters"][0]["cluster"]["server"])')
source /home/electra/.secrets/vixens-dev/proxmox-env.sh
[[ $server == "$VIXENS_DEV_KUBERNETES_API_ENDPOINT" ]]
kubectl --kubeconfig "$KUBECONFIG" get --raw=/readyz >/dev/null
for _ in $(seq 1 240); do
  [[ $(kubectl --kubeconfig "$KUBECONFIG" get application core-truenas-dev-csi -n argocd -o jsonpath='{.status.health.status}' 2>/dev/null || true) == Healthy ]] && break
  sleep 5
done
[[ $(kubectl --kubeconfig "$KUBECONFIG" get application core-truenas-dev-csi -n argocd -o jsonpath='{.status.health.status}') == Healthy ]]
! kubectl --kubeconfig "$KUBECONFIG" get namespace "$NAMESPACE" >/dev/null 2>&1 || { echo "fixture namespace already exists" >&2; exit 73; }

kubectl --kubeconfig "$KUBECONFIG" apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: $NAMESPACE
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: $PVC
  namespace: $NAMESPACE
spec:
  accessModes: [ReadWriteMany]
  resources: {requests: {storage: 64Mi}}
  storageClassName: storage-rwx-delete
---
apiVersion: v1
kind: Pod
metadata:
  name: $WRITER
  namespace: $NAMESPACE
spec:
  restartPolicy: Never
  securityContext:
    fsGroup: 1000
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: writer
      image: busybox:1.36.1
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        allowPrivilegeEscalation: false
        capabilities: {drop: [ALL]}
      command: [/bin/sh, -ec]
      args: ['echo rwx-e2e-sentinel > /data/sentinel; sleep 600']
      volumeMounts: [{name: data, mountPath: /data}]
  volumes:
    - name: data
      persistentVolumeClaim: {claimName: $PVC}
EOF
created=true
kubectl --kubeconfig "$KUBECONFIG" wait -n "$NAMESPACE" --for=jsonpath='{.status.phase}'=Running pod/$WRITER --timeout=180s
PV=$(kubectl --kubeconfig "$KUBECONFIG" get pvc -n "$NAMESPACE" "$PVC" -o jsonpath='{.spec.volumeName}')
[[ -n $PV ]]
writer_node=$(kubectl --kubeconfig "$KUBECONFIG" get pod -n "$NAMESPACE" "$WRITER" -o jsonpath='{.spec.nodeName}')
reader_node=$(kubectl --kubeconfig "$KUBECONFIG" get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | grep -vx "$writer_node" | head -n1)
[[ -n $reader_node ]]

kubectl --kubeconfig "$KUBECONFIG" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: $READER
  namespace: $NAMESPACE
spec:
  nodeName: $reader_node
  restartPolicy: Never
  securityContext:
    fsGroup: 1000
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: reader
      image: busybox:1.36.1
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        allowPrivilegeEscalation: false
        capabilities: {drop: [ALL]}
      command: [/bin/sh, -ec]
      args: ['for n in \$(seq 1 60); do test "\$(cat /data/sentinel 2>/dev/null || true)" = rwx-e2e-sentinel && exit 0; sleep 2; done; exit 1']
      volumeMounts: [{name: data, mountPath: /data}]
  volumes:
    - name: data
      persistentVolumeClaim: {claimName: $PVC}
EOF
kubectl --kubeconfig "$KUBECONFIG" wait -n "$NAMESPACE" --for=jsonpath='{.status.phase}'=Succeeded pod/$READER --timeout=180s
[[ $(kubectl --kubeconfig "$KUBECONFIG" get pod -n "$NAMESPACE" "$READER" -o jsonpath='{.spec.nodeName}') == "$reader_node" ]]
printf 'rwx_smoke=passed writer_node=%s reader_node=%s pv=%s\n' "$writer_node" "$reader_node" "$PV"
