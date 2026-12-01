#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_dir="${root}/terraform/environments/dev-talos-proxmox"

for file in backend.tf versions.tf providers.tf variables.tf main.tf README.md terraform.tfvars.example; do
  [[ -f "${env_dir}/${file}" ]]
done

grep -Fq 'backend "local"' "${env_dir}/backend.tf"
grep -Fq 'path = "state/terraform.tfstate"' "${env_dir}/backend.tf"
grep -Fq 'bpg/proxmox' "${env_dir}/versions.tf"
grep -Fq 'siderolabs/talos' "${env_dir}/versions.tf"
grep -Fq '192.168.199.252:8006/api2/json' "${env_dir}/variables.tf"
grep -Fq 'var.proxmox_node_name == "proxmox"' "${env_dir}/variables.tf"
grep -Fq 'datastore_id = "data"' "${env_dir}/main.tf"
grep -Fq 'file_id = var.talos_iso_file_id' "${env_dir}/main.tf"
grep -Fq 'bridge      = var.network.bridge' "${env_dir}/main.tf"
grep -Fq 'l2_announcements_enabled = false' "${env_dir}/main.tf"
grep -Fq 'external_ips_enabled     = false' "${env_dir}/main.tf"
grep -Fq 'https://github.com/charchess/vixens-core.git' "${env_dir}/main.tf"
grep -Fq 'git_branch             = var.git_revision' "${env_dir}/main.tf"
grep -Fq 'PROXMOX_VE_API_TOKEN' "${env_dir}/providers.tf"
! grep -R -E '192\.168\.111\.|local-lvm|truenas-csi' "${env_dir}" --include='*.tf'

printf 'PASS: dev-talos-proxmox capability contract is isolated.\n'
