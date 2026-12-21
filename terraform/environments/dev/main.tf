locals {
  runtime_dir      = "${path.module}/runtime"
  kubeconfig_path  = "${local.runtime_dir}/kubeconfig"
  talosconfig_path = "${local.runtime_dir}/talosconfig"
  openbao_backend  = "https://openbao.dev.truxonline.com"
  openbao_backend_dns_override = {
    hostname = trimsuffix(trimprefix(local.openbao_backend, "https://"), "/")
    address  = "192.168.208.220"
  }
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
      condition = alltrue([
        for node in values(merge(var.control_plane_nodes, var.worker_nodes)) :
        startswith(node.delivery_ip, "192.168.199.") && startswith(node.ip_address, "192.168.208.") && startswith(node.internal_ip, "192.168.111.")
      ])
      error_message = "Talos delivery addresses must remain on native VLAN 199; final VLAN 208 and internal VLAN 111 addresses must remain in their approved subnets."
    }
    precondition {
      condition     = length(distinct([for node in values(merge(var.control_plane_nodes, var.worker_nodes)) : node.vm_id])) == 3 && length(distinct([for node in values(merge(var.control_plane_nodes, var.worker_nodes)) : node.mac_address])) == 3 && length(distinct([for node in values(merge(var.control_plane_nodes, var.worker_nodes)) : node.delivery_ip])) == 3 && length(distinct([for node in values(merge(var.control_plane_nodes, var.worker_nodes)) : node.ip_address])) == 3 && length(distinct([for node in values(merge(var.control_plane_nodes, var.worker_nodes)) : node.internal_ip])) == 3
      error_message = "The control-plane and two workers require unique VM IDs, MACs, delivery IPs, final IPs and internal IPs."
    }
  }
}

module "talos" {
  source = "../../modules/talos-proxmox"

  cluster_name        = var.cluster.name
  cluster_endpoint    = var.cluster.endpoint
  talos_version       = var.cluster.talos_version
  kubernetes_version  = var.cluster.kubernetes_version
  talos_image         = var.cluster.talos_image
  pod_subnet          = var.cluster.pod_subnet
  service_subnet      = var.cluster.service_subnet
  control_plane_nodes = var.control_plane_nodes
  worker_nodes        = var.worker_nodes
  network_vlan_id     = var.network.vlan_id
  network_prefix      = var.network.prefix
  network_gateway     = var.network.gateway
  nameservers         = var.network.dns
  internal_vlan_id    = var.internal_network.vlan_id
  internal_prefix     = var.internal_network.prefix
  user_volume_configs = [{
    apiVersion = "v1alpha1"
    kind       = "UserVolumeConfig"
    name       = "vixens-dev-rwo"
    provisioning = {
      diskSelector = { match = "disk.dev_path == '/dev/sdb'" }
      minSize      = "30GiB"
      grow         = true
    }
  }]

  # API resources wait until the VM exists. A fresh installer reaches Talos
  # maintenance mode through DHCP on native VLAN 199, then receives its config.
  vm_ready = merge(
    { for name, vm in proxmox_virtual_environment_vm.talos_control_plane : name => vm.id },
    { for name, vm in proxmox_virtual_environment_vm.talos_worker : name => vm.id },
  )
}

resource "proxmox_virtual_environment_vm" "talos_control_plane" {
  for_each = var.control_plane_nodes

  name            = each.value.vm_name
  node_name       = var.proxmox_node_name
  vm_id           = each.value.vm_id
  started         = true
  stop_on_destroy = true
  bios            = "ovmf"
  machine         = "q35"
  scsi_hardware   = "virtio-scsi-single"

  # Core-only dev needs 7.5 GiB during Argo reconciliation. Keeping the balloon
  # target equal to the ceiling leaves the device enabled without shrinking the
  # Talos guest below its tested capacity; the VLAN probe remains stopped.
  cpu {
    cores = 2
    type  = "host"
  }

  efi_disk {
    datastore_id      = "data"
    type              = "4m"
    pre_enrolled_keys = false
  }

  memory {
    dedicated = 7500
    floating  = 7500
  }

  disk {
    datastore_id = "data"
    interface    = "scsi0"
    size         = 64
    iothread     = true
  }

  # Dedicated disposable local-PVC backing disk. Talos mounts the matching
  # UserVolumeConfig at /var/mnt/vixens-dev-rwo.
  disk {
    datastore_id = "data"
    interface    = "scsi1"
    size         = 32
    iothread     = true
  }

  cdrom {
    interface = "ide3"
    enabled   = true
    file_id   = var.talos_installer_iso_file_id
  }

  # net0 is native/untagged VLAN 199 for first-boot Talos DHCP delivery. Its
  # explicit trunks let Talos terminate final VLANs 208 and 111 on the same NIC.
  network_device {
    bridge      = var.network.bridge
    mac_address = each.value.mac_address
    trunks      = join(";", [for vlan_id in var.network.trunk_vlan_ids : tostring(vlan_id)])
  }

  operating_system {
    type = "l26"
  }

  # Prefer the installed disk. A blank disk falls through to ide3 on the first
  # boot; after installation, future reboots avoid the installer halt guard.
  boot_order = ["scsi0", "ide3"]

  lifecycle {
    # The installer ISO is needed only for the first blank-disk boot. Talos
    # disables/ejects it after installation; do not reattach it on later plans.
    ignore_changes = [cdrom]

    precondition {
      condition     = var.deployment_enabled
      error_message = "VM creation is disabled until deployment_enabled=true is reviewed."
    }
  }

  depends_on = [terraform_data.capability_contract]
}

resource "proxmox_virtual_environment_vm" "talos_worker" {
  for_each        = var.worker_nodes
  name            = each.value.vm_name
  node_name       = var.proxmox_node_name
  vm_id           = each.value.vm_id
  started         = true
  stop_on_destroy = true
  bios            = "ovmf"
  machine         = "q35"
  scsi_hardware   = "virtio-scsi-single"

  cpu {
    cores = 1
    type  = "host"
  }
  efi_disk {
    datastore_id      = "data"
    type              = "4m"
    pre_enrolled_keys = false
  }
  memory {
    dedicated = 4096
    floating  = 4096
  }
  disk {
    datastore_id = "data"
    interface    = "scsi0"
    size         = 32
    iothread     = true
  }

  # The local-path StorageClasses may bind a claim on either worker. Give every
  # schedulable worker the UserVolumeConfig-selected backing disk.
  disk {
    datastore_id = "data"
    interface    = "scsi1"
    size         = 32
    iothread     = true
  }
  cdrom {
    interface = "ide3"
    enabled   = true
    file_id   = var.talos_installer_iso_file_id
  }
  network_device {
    bridge      = var.network.bridge
    mac_address = each.value.mac_address
    trunks      = join(";", [for vlan_id in var.network.trunk_vlan_ids : tostring(vlan_id)])
  }
  operating_system { type = "l26" }
  boot_order = ["scsi0", "ide3"]
  lifecycle {
    ignore_changes = [cdrom]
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
    name                   = "talos-proxmox-dev"
    k8s_service_host       = "localhost"
    k8s_service_port       = 7445
    kube_proxy_replacement = true
    # CiliumL2AnnouncementPolicy is part of the dev ingress contract; without
    # the controller enabled, the LoadBalancer VIP is not announced on VLAN 208.
    l2_announcements_enabled = true
    external_ips_enabled     = false
  }
}

resource "terraform_data" "coredns_bootstrap" {
  # The dev OpenBao hostname stays in all workload configuration. Fresh dev
  # nodes resolve it to the private TLS listener on the reachable management
  # network, preserving hostname/SNI validation without a production dependency.
  # Hash this declared tuple so a bootstrap-only DNS correction reruns even
  # when the Talos kubeconfig itself has not changed.
  triggers_replace = [
    local_sensitive_file.kubeconfig.id,
    sha256(jsonencode(local.openbao_backend_dns_override)),
  ]

  provisioner "local-exec" {
    environment = {
      KUBECONFIG      = local.kubeconfig_path
      OPENBAO_BACKEND = local.openbao_backend
    }
    command = <<-EOT
      set -euo pipefail
      kubectl -n kube-system apply -f - <<'EOF'
      apiVersion: v1
      kind: ConfigMap
      metadata:
        name: coredns
        labels:
          k8s-app: kube-dns
          app.kubernetes.io/name: coredns
      data:
        Corefile: |
          .:53 {
              # This must be a plugin inside the root server block. A top-level
              # `hosts {}` is parsed as a separate `hosts.` zone and leaves
              # ordinary workload queries on the default upstream path.
              hosts {
                  ${local.openbao_backend_dns_override.address} ${local.openbao_backend_dns_override.hostname}
                  fallthrough
              }
              errors
              health {
                  lameduck 5s
              }
              ready
              log . {
                  class error
              }
              prometheus :9153
              kubernetes cluster.local in-addr.arpa ip6.arpa {
                  pods insecure
                  fallthrough in-addr.arpa ip6.arpa
                  ttl 30
              }
              forward . 192.168.200.69 1.1.1.1 {
                policy sequential
                health_check 5s
                max_concurrent 1000
              }
              cache 30 {
                  disable success cluster.local
                  disable denial cluster.local
              }
              loop
              reload
              loadbalance
          }
      EOF
      # First-image pulls and CNI readiness can legitimately exceed five minutes.
      # Wait up to 15 minutes for the actual Available condition, rather than
      # turning a still-converging bootstrap into a failed E2E run.
      deadline=$(( $(date +%s) + 900 ))
      until kubectl -n kube-system wait --for=condition=Available deployment/coredns --timeout=20s >/dev/null 2>&1; do
        if [ "$(date +%s)" -ge "$deadline" ]; then
          kubectl -n kube-system get deployment,coredns,pods -l k8s-app=kube-dns -o wide >&2 || true
          kubectl -n kube-system get events --sort-by=.lastTimestamp | tail -40 >&2 || true
          exit 1
        fi
        sleep 5
      done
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
