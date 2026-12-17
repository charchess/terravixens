#!/usr/bin/env bash
# Contract: dev SCSI disks with iothread use the Proxmox-compatible controller.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
main="${root}/terraform/environments/dev/main.tf"

python3 - "$main" <<'PY'
import re
import sys

source = open(sys.argv[1], encoding="utf-8").read()

for resource in ("talos_control_plane", "talos_worker"):
    match = re.search(
        rf'resource "proxmox_virtual_environment_vm" "{resource}" \{{(.*?)(?=\nresource |\Z)',
        source,
        re.DOTALL,
    )
    if not match:
        raise SystemExit(f"FAIL: missing dev {resource} VM resource")

    block = match.group(1)
    if not re.search(r'scsi_hardware\s*=\s*"virtio-scsi-single"', block):
        raise SystemExit(
            f"FAIL: dev {resource} does not configure virtio-scsi-single for iothread disks"
        )

    disks = re.findall(r'\n  disk \{(.*?)\n  \}', block, re.DOTALL)
    required = {"scsi0", "scsi1"}
    observed = set()
    for disk in disks:
        interface = re.search(r'interface\s*=\s*"(scsi[0-9]+)"', disk)
        if interface and interface.group(1) in required:
            if not re.search(r'iothread\s*=\s*true', disk):
                raise SystemExit(
                    f"FAIL: dev {resource} {interface.group(1)} must enable iothread"
                )
            observed.add(interface.group(1))

    if observed != required:
        raise SystemExit(
            f"FAIL: dev {resource} must define iothread-enabled SCSI disks {sorted(required)}"
        )

print("PASS: dev control-plane and worker SCSI disks use virtio-scsi-single with iothread.")
PY
