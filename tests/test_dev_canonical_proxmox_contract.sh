#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_dir="${root}/terraform/environments/dev"

for file in backend.tf versions.tf providers.tf variables.tf main.tf README.md terraform.tfvars.example; do
  [[ -f "${env_dir}/${file}" ]]
done

[[ ! -e "${root}/terraform/environments/dev-k3d" ]]
[[ ! -e "${root}/terraform/environments/dev-k3s" ]]
[[ ! -e "${root}/terraform/environments/dev-talos-proxmox" ]]
[[ ! -e "${root}/terraform/environments/test" ]]
[[ ! -e "${root}/terraform/environments/staging" ]]
[[ -d "${root}/terraform/environments/prod" ]]

grep -Fq 'backend "local"' "${env_dir}/backend.tf"
grep -Fq 'path = "state/terraform.tfstate"' "${env_dir}/backend.tf"
grep -Fq 'bpg/proxmox' "${env_dir}/versions.tf"
grep -Fq 'siderolabs/talos' "${env_dir}/versions.tf"
grep -Fq '192.168.199.252:8006/api2/json' "${env_dir}/variables.tf"
grep -Fq 'var.proxmox_node_name == "proxmox"' "${env_dir}/variables.tf"
grep -Fq 'datastore_id = "data"' "${env_dir}/main.tf"
grep -Fq 'file_id = var.talos_iso_file_id' "${env_dir}/main.tf"
grep -Fq 'bridge      = var.network.bridge' "${env_dir}/main.tf"
grep -Fq 'vlan_id     = var.network.vlan_id' "${env_dir}/main.tf"
grep -Fq 'bridge = var.internal_network.bridge' "${env_dir}/main.tf"
grep -Fq 'trunks = tostring(var.internal_network.vlan_id)' "${env_dir}/main.tf"
grep -Fq 'var.network.bridge == "vmbr0" && var.network.vlan_id == 208' "${env_dir}/variables.tf"
grep -Fq 'var.internal_network.bridge == "vmbr111" && var.internal_network.vlan_id == 111' "${env_dir}/variables.tf"
grep -Fq 'length(var.control_plane_nodes) == 1' "${env_dir}/variables.tf"
grep -Fq 'dedicated = 4096' "${env_dir}/main.tf"
grep -Fq 'cores = 2' "${env_dir}/main.tf"
grep -Fq 'internal_interface  = var.internal_network.interface' "${env_dir}/main.tf"
grep -Fq 'interface = var.internal_interface' "${root}/terraform/modules/talos-proxmox/main.tf"
grep -Fq 'vlanId    = var.internal_vlan_id' "${root}/terraform/modules/talos-proxmox/main.tf"
grep -Fq 'routes    = []' "${root}/terraform/modules/talos-proxmox/main.tf"
grep -Fq 'l2_announcements_enabled = false' "${env_dir}/main.tf"
grep -Fq 'external_ips_enabled     = false' "${env_dir}/main.tf"
grep -Fq 'https://github.com/charchess/vixens-core.git' "${env_dir}/main.tf"
grep -Fq 'git_branch             = var.git_revision' "${env_dir}/main.tf"
grep -Fq 'PROXMOX_VE_API_TOKEN' "${env_dir}/providers.tf"
! grep -R -E '192\.168\.111\.|local-lvm|truenas-csi' "${env_dir}" --include='*.tf'

grep -Fq 'dev-talos-proxmox' "${root}/docs/environment-topology-transition.md"
grep -Fq 'dev-k3d' "${root}/docs/environment-topology-transition.md"

printf 'PASS: canonical dev is the isolated Proxmox Talos implementation.\n'
