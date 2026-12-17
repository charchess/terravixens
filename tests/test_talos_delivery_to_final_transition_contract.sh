#!/usr/bin/env bash
# Contract: fresh-node configuration keeps native delivery reachable until the
# provider receives the apply response; later lifecycle calls use VLAN 208.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
module="$root/terraform/modules/talos-proxmox/main.tf"
python3 - "$module" <<'PY'
import sys
text = open(sys.argv[1]).read()

def block(start_marker):
    start = text.index(start_marker)
    depth = 0
    for index in range(start, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise SystemExit(f"FAIL: unclosed block {start_marker}")

for patch in ("control_plane_patches", "worker_patches"):
    start = text.index(f"{patch} =")
    end = text.index("  }\n}", start)
    body = text[start:end]
    if "dhcp = true" not in body:
        raise SystemExit(f"FAIL: {patch} removes the native delivery lease during auto apply")

for resource in ("talos_machine_bootstrap", "talos_cluster_kubeconfig"):
    body = block(f'resource "{resource}" "this" {{')
    if body.count("values(var.control_plane_nodes)[0].ip_address") != 2:
        raise SystemExit(f"FAIL: {resource} does not use the final control-plane identity")

client_config = block('data "talos_client_configuration" "this" {')
if client_config.count("node.ip_address") != 2:
    raise SystemExit("FAIL: generated talosconfig does not use final control-plane identities")

print("PASS: delivery survives configuration apply; bootstrap, kubeconfig and talosconfig use final identities")
PY
