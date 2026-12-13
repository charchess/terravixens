#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_dir="${root}/terraform/environments/dev"
module_dir="${root}/terraform/modules/talos-proxmox"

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
grep -Fq 'file_id   = var.talos_installer_iso_file_id' "${env_dir}/main.tf"
grep -Fq 'var.network.bridge == "vmbr0"' "${env_dir}/variables.tf"
grep -Fq 'var.network.delivery_vlan_id == 199' "${env_dir}/variables.tf"
grep -Fq 'var.network.trunk_vlan_ids == tolist([208, 111])' "${env_dir}/variables.tf"
grep -Fq 'trunks      = join(";", [for vlan_id in var.network.trunk_vlan_ids : tostring(vlan_id)])' "${env_dir}/main.tf"
[[ $(grep -c 'resource "proxmox_virtual_environment_vm" "talos_' "${env_dir}/main.tf") -eq 2 ]]
[[ $(grep -c 'network_device {' "${env_dir}/main.tf") -eq 2 ]]
grep -Fq 'resource "proxmox_virtual_environment_vm" "talos_worker"' "${env_dir}/main.tf"
grep -Fq 'for_each        = var.worker_nodes' "${env_dir}/main.tf"
grep -Fq 'cores = 1' "${env_dir}/main.tf"
grep -Fq 'dedicated = 4096' "${env_dir}/main.tf"
grep -Fq 'length(var.worker_nodes) == 2' "${env_dir}/variables.tf"
! grep -R -E 'vmbr111|eth1\.111|NoCloud|nocloud|cidata|user_data_file_id|proxmox_virtual_environment_file' "${env_dir}" --exclude-dir=.terraform --include='*.tf'
grep -Fq 'delivery_ip = string' "${env_dir}/variables.tf"
grep -Fq 'delivery_ip = string' "${module_dir}/variables.tf"
grep -Fq 'DELIVERY_IP="${each.value.delivery_ip}"' "${module_dir}/main.tf"
grep -Fq 'FINAL_IP="${each.value.ip_address}"' "${module_dir}/main.tf"
grep -Fq 'deviceSelector = {' "${module_dir}/main.tf"
grep -Fq 'hardwareAddr = node.mac_address' "${module_dir}/main.tf"
grep -Fq 'physical     = true' "${module_dir}/main.tf"
! grep -Fq 'network_interface' "${module_dir}/variables.tf"
grep -Fq 'vlanId    = var.network_vlan_id' "${module_dir}/main.tf"
grep -Fq 'vlanId    = var.internal_vlan_id' "${module_dir}/main.tf"
grep -Fq 'routes    = []' "${module_dir}/main.tf"
grep -Fq 'depends_on = [var.vm_ready]' "${module_dir}/main.tf"
! grep -Fq 'interface = var.internal_interface' "${module_dir}/main.tf"
! grep -Fq 'internal_interface' "${module_dir}/variables.tf"
grep -Fq 'l2_announcements_enabled = true' "${env_dir}/main.tf"
grep -Fq 'external_ips_enabled     = false' "${env_dir}/main.tf"
grep -Fq 'https://github.com/charchess/vixens-core.git' "${env_dir}/main.tf"
grep -Fq 'git_branch             = var.git_revision' "${env_dir}/main.tf"
grep -Fq 'PROXMOX_VE_API_TOKEN' "${env_dir}/providers.tf"
! grep -R -E 'local-lvm|truenas-csi' "${env_dir}" --include='*.tf'

grep -Fq 'dev-talos-proxmox' "${root}/docs/environment-topology-transition.md"
grep -Fq 'delivery bootstrap record' "${env_dir}/README.md"
grep -Fq 'ServiceMonitor' "${root}/docs/dev-talos-proxmox-delivery-bootstrap.md"

printf 'PASS: canonical dev uses one native-VLAN-199 delivery NIC with Talos-owned VLAN 208/111 trunks.\n'
