locals {
  runtime_dir      = "${path.module}/runtime"
  kubeconfig_path  = "${local.runtime_dir}/kubeconfig"
  talosconfig_path = "${local.runtime_dir}/talosconfig"
}

resource "terraform_data" "capability_contract" {
  input = {
    environment       = "dev"
    proxmox_endpoint  = var.proxmox_endpoint
    proxmox_node      = var.proxmox_node_name
    vm_disk_datastore = "data"
    iso_datastore     = "local"
    gitops_repository = "https://github.com/charchess/vixens-core.git"
    gitops_overlay    = "argocd/overlays/dev"
  }

  lifecycle {
    precondition {
      condition     = var.deployment_enabled
      error_message = "Set deployment_enabled=true only after the saved plan is reviewed for this dev environment."
    }
    precondition {
      condition     = alltrue([for node in values(var.control_plane_nodes) : startswith(node.ip_address, "192.168.208.") && startswith(node.internal_ip, "172.20.111.")])
      error_message = "Talos VLAN 208 addresses must remain on 192.168.208.0/24 and internal addresses must remain in the isolated internal_network.cidr."
    }
  }
}

module "talos" {
  source = "../../modules/talos-proxmox"

  cluster_name        = var.cluster.name
  cluster_endpoint    = var.cluster.endpoint
  talos_version       = var.cluster.talos_version
  talos_image         = var.cluster.talos_image
  pod_subnet          = var.cluster.pod_subnet
  service_subnet      = var.cluster.service_subnet
  control_plane_nodes = var.control_plane_nodes
  network_interface   = var.network.interface
  network_vlan_id     = var.network.vlan_id
  network_prefix      = var.network.prefix
  network_gateway     = var.network.gateway
  nameservers         = var.network.dns
  internal_interface  = var.internal_network.interface
  internal_vlan_id    = var.internal_network.vlan_id
  internal_prefix     = var.internal_network.prefix

  # Do not make the whole module depend on the VM: its generated MachineConfig
  # is the input for the VM's first-boot NoCloud seed. API resources inside the
  # module wait on this map instead.
  vm_ready = {
    for name, vm in proxmox_virtual_environment_vm.talos_control_plane : name => vm.id
  }
}

resource "proxmox_virtual_environment_file" "talos_nocloud_user_data" {
  for_each = var.control_plane_nodes

  content_type = "snippets"
  datastore_id = "local"
  node_name    = var.proxmox_node_name
  file_mode    = "0600"

  source_raw {
    data      = module.talos.initial_machine_configurations[each.key]
    file_name = "vixens-dev-${each.key}-talos-nocloud.yaml"
  }
}

resource "proxmox_virtual_environment_vm" "talos_control_plane" {
  for_each = var.control_plane_nodes

  name      = each.value.name
  node_name = var.proxmox_node_name
  vm_id     = each.value.vm_id
  started   = true

  # The physical dev host has 7.6 GiB total RAM; retain host headroom.
  cpu {
    cores = 2
  }

  memory {
    dedicated = 4096
  }

  disk {
    datastore_id = "data"
    interface    = "scsi0"
    size         = 64
    iothread     = true
  }

  cdrom {
    interface = "ide3"
    enabled   = true
    file_id   = var.talos_nocloud_iso_file_id
  }

  # Proxmox builds the cidata config drive from the snippet. Talos NoCloud
  # reads it on first boot, before Terraform reaches the Talos API over eth0.208.
  initialization {
    datastore_id      = "data"
    interface         = "ide2"
    user_data_file_id = proxmox_virtual_environment_file.talos_nocloud_user_data[each.key].id
  }

  network_device {
    bridge      = var.network.bridge
    mac_address = each.value.mac_address
    trunks      = tostring(var.network.vlan_id)
  }

  # This NIC is a VLAN 111 trunk on the isolated, portless Proxmox bridge.
  # Talos terminates VLAN 111 itself; do not assign a Proxmox access VLAN here.
  network_device {
    bridge = var.internal_network.bridge
    trunks = tostring(var.internal_network.vlan_id)
  }

  operating_system {
    type = "l26"
  }

  # Install Talos from the attached installer ISO before the blank runtime disk.
  boot_order = ["ide3", "scsi0"]

  lifecycle {
    precondition {
      condition     = var.deployment_enabled
      error_message = "VM creation is disabled until deployment_enabled=true is reviewed."
    }
  }

  depends_on = [terraform_data.capability_contract]
}

resource "local_sensitive_file" "kubeconfig" {
  content              = module.talos.kubeconfig
  filename             = local.kubeconfig_path
  file_permission      = "0600"
  directory_permission = "0700"
}

resource "local_sensitive_file" "talosconfig" {
  content              = module.talos.talosconfig
  filename             = local.talosconfig_path
  file_permission      = "0600"
  directory_permission = "0700"
}

resource "terraform_data" "wait_for_k8s_api" {
  triggers_replace = [local_sensitive_file.kubeconfig.id]

  provisioner "local-exec" {
    command = "${path.module}/../../../scripts/wait-for-k8s-api.sh ${local.kubeconfig_path}"
  }

  depends_on = [local_sensitive_file.kubeconfig]
}

module "shared" {
  source = "../../modules/shared"

  environment     = "dev"
  loadbalancer_ip = ""
}

module "cilium" {
  source = "../../modules/cilium"

  chart_version             = module.shared.chart_versions.cilium
  cilium_agent_capabilities = module.shared.cilium_config.agent_capabilities
  cilium_clean_capabilities = module.shared.cilium_config.clean_capabilities
  control_plane_tolerations = module.shared.control_plane_tolerations
  timeout                   = module.shared.timeouts.helm_install
  talos_cluster_module      = module.talos
  wait_for_k8s_api          = terraform_data.wait_for_k8s_api
  cilium_l2                 = null
  kubeconfig_path           = local.kubeconfig_path
  platform = {
    name                     = "talos-proxmox-dev"
    k8s_service_host         = "localhost"
    k8s_service_port         = 7445
    kube_proxy_replacement   = true
    l2_announcements_enabled = false
    external_ips_enabled     = false
  }
}

resource "terraform_data" "coredns_bootstrap" {
  triggers_replace = [local_sensitive_file.kubeconfig.id]

  provisioner "local-exec" {
    environment = { KUBECONFIG = local.kubeconfig_path }
    command     = <<-EOT
      set -euo pipefail
      kubectl -n kube-system rollout status deployment/coredns --timeout=5m
      kubectl -n kube-system get configmap coredns >/dev/null
    EOT
  }

  depends_on = [module.cilium]
}

module "argocd" {
  source = "../../modules/argocd"

  chart_version          = module.shared.chart_versions.argocd
  environment            = "dev"
  git_branch             = var.git_revision
  git_repository_url     = "https://github.com/charchess/vixens-core.git"
  bootstrap_seed_enabled = true
  argocd_config = {
    service_type      = "ClusterIP"
    loadbalancer_ip   = ""
    hostname          = ""
    insecure          = false
    disable_auth      = false
    anonymous_enabled = false
    self_heal         = true
  }
  control_plane_tolerations    = module.shared.control_plane_tolerations
  timeout                      = module.shared.timeouts.helm_install
  openbao_bootstrap_token_path = var.openbao_bootstrap_token_path
  kubeconfig_path              = local.kubeconfig_path
  cilium_module                = module.cilium
  root_app_template_path       = "${path.module}/../../manifests/argocd/root-app.yaml.tpl"

  depends_on = [terraform_data.coredns_bootstrap]
}
