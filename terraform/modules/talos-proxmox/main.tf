resource "talos_machine_secrets" "cluster" {
  talos_version = var.talos_version
}

locals {
  # Talos 1.14 uses a separate configuration document for host identity.
  # Keep it in the active Proxmox/Talos module, not in an unused generic module.
  hostname_patches = merge(
    { for name, node in var.control_plane_nodes : name => yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      hostname   = node.name
      auto       = "off"
    }) },
    { for name, node in var.worker_nodes : name => yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      hostname   = node.name
      auto       = "off"
    }) },
  )

  control_plane_patches = {
    for name, node in var.control_plane_nodes : name => yamlencode({
      machine = {
        install = {
          disk  = "/dev/sda"
          image = var.talos_image
        }
        files = [{
          content     = "InitiatorName=iqn.2026-12.com.truxonline.vixens:${node.name}\n"
          permissions = 420
          path        = "/etc/iscsi/initiatorname.iscsi"
          op          = "create"
        }]
        network = {
          interfaces = [{
            # Bind the parent NIC by its stable Proxmox MAC.  Interface names
            # are guest-enumeration details and may change after recreate.
            # `physical: true` prevents a VLAN child that inherits the MAC from
            # matching its own selector and recursively creating VLAN links.
            deviceSelector = {
              hardwareAddr = node.mac_address
              physical     = true
            }
            # Keep the native VLAN 199 lease while auto-apply changes this
            # node to its VLAN 208 identity. The provider receives the apply
            # response through this parent link; later bootstrap and kubeconfig
            # calls deliberately use the final VLAN 208 identity.
            dhcp = true
            # net0 is a Proxmox trunk. Talos terminates VLAN 208 after
            # receiving the first MachineConfig through VLAN 199.
            vlans = [{
              vlanId    = var.network_vlan_id
              addresses = ["${node.ip_address}/${var.network_prefix}"]
              routes = [{
                network = "0.0.0.0/0"
                gateway = var.network_gateway
              }]
              }, {
              # Secondary internal lane: no default route; keep bootstrap/API
              # on the routable VLAN 208 until this lane is live-verified.
              vlanId    = var.internal_vlan_id
              addresses = ["${node.internal_ip}/${var.internal_prefix}"]
              routes    = []
            }]
          }]
          nameservers = var.nameservers
        }
        kubelet = {
          extraArgs = { "node-ip" = node.ip_address }
          extraMounts = [{
            source      = "/etc/iscsi"
            destination = "/etc/iscsi"
            type        = "bind"
            options     = ["bind", "rshared", "rw"]
          }]
        }
        features = {
          # Avoid the local 127.0.0.53 stub during first boot; containerd
          # resolves registry names directly through the declared DNS servers.
          # Keep the generated machine configuration valid on Talos 1.14+ and
          # match the production DNS contract: host DNS serves Kubernetes DNS.
          hostDNS = {
            enabled              = false
            forwardKubeDNSToHost = false
          }
        }
      }
      cluster = {
        network = {
          podSubnets     = [var.pod_subnet]
          serviceSubnets = [var.service_subnet]
          cni            = { name = "none" }
        }
        proxy     = { disabled = true }
        apiServer = { certSANs = [split(":", trimprefix(var.cluster_endpoint, "https://"))[0]] }
      }
    })
  }
  worker_patches = {
    for name, node in var.worker_nodes : name => yamlencode({
      machine = {
        install = { disk = "/dev/sda", image = var.talos_image }
        files = [{
          content     = "InitiatorName=iqn.2026-12.com.truxonline.vixens:${node.name}\n"
          permissions = 420
          path        = "/etc/iscsi/initiatorname.iscsi"
          op          = "create"
        }]
        network = {
          interfaces = [{
            deviceSelector = {
              hardwareAddr = node.mac_address
              physical     = true
            }
            # Preserve native VLAN 199 long enough for the first auto-apply
            # response; lifecycle operations use this worker's VLAN 208 IP.
            dhcp = true
            vlans = [{
              vlanId    = var.network_vlan_id
              addresses = ["${node.ip_address}/${var.network_prefix}"]
              routes    = [{ network = "0.0.0.0/0", gateway = var.network_gateway }]
              }, {
              vlanId    = var.internal_vlan_id
              addresses = ["${node.internal_ip}/${var.internal_prefix}"]
              routes    = []
            }]
          }]
          nameservers = var.nameservers
        }
        kubelet = {
          extraArgs = { "node-ip" = node.ip_address }
          extraMounts = [{
            source      = "/etc/iscsi"
            destination = "/etc/iscsi"
            type        = "bind"
            options     = ["bind", "rshared", "rw"]
          }]
        }
        features = {
          hostDNS = {
            enabled              = false
            forwardKubeDNSToHost = false
          }
        }
      }
      cluster = {
        network = {
          podSubnets     = [var.pod_subnet]
          serviceSubnets = [var.service_subnet]
          cni            = { name = "none" }
        }
        proxy = { disabled = true }
      }
    })
  }
}

data "talos_machine_configuration" "control_plane" {
  for_each           = var.control_plane_nodes
  cluster_name       = var.cluster_name
  cluster_endpoint   = var.cluster_endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.cluster.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  config_patches = concat(
    [local.control_plane_patches[each.key]],
    [local.hostname_patches[each.key]],
    [for volume in var.user_volume_configs : yamlencode(volume)],
  )
}

data "talos_machine_configuration" "worker" {
  for_each           = var.worker_nodes
  cluster_name       = var.cluster_name
  cluster_endpoint   = var.cluster_endpoint
  machine_type       = "worker"
  machine_secrets    = talos_machine_secrets.cluster.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  config_patches = concat(
    [local.worker_patches[each.key]],
    [local.hostname_patches[each.key]],
    [for volume in var.user_volume_configs : yamlencode(volume)],
  )
}

# Fresh installer media obtains DHCP on vmbr0's native VLAN 199 and exposes the
# insecure Talos API there. Once configured, the same node is reached on final
# VLAN 208. This mirrors production's delivery-IP fallback without seed media.
data "external" "node_endpoint" {
  for_each = var.control_plane_nodes

  program = ["bash", "-c", <<-EOT
    FINAL_IP="${each.value.ip_address}"
    DELIVERY_IP="${each.value.delivery_ip}"
    if timeout 2 bash -c "echo > /dev/tcp/$FINAL_IP/50000" 2>/dev/null; then
      echo "{\"ip\": \"$FINAL_IP\", \"existing\": \"true\"}"
    else
      echo "{\"ip\": \"$DELIVERY_IP\", \"existing\": \"false\"}"
    fi
  EOT
  ]
}

# Workers follow the same delivery-IP → final-IP transition as the control plane.
data "external" "worker_endpoint" {
  for_each = var.worker_nodes

  program = ["bash", "-c", <<-EOT
    FINAL_IP="${each.value.ip_address}"
    DELIVERY_IP="${each.value.delivery_ip}"
    if timeout 2 bash -c "echo > /dev/tcp/$FINAL_IP/50000" 2>/dev/null; then
      echo "{\"ip\": \"$FINAL_IP\"}"
    else
      echo "{\"ip\": \"$DELIVERY_IP\"}"
    fi
  EOT
  ]
}

resource "talos_machine_configuration_apply" "control_plane" {
  for_each                    = var.control_plane_nodes
  client_configuration        = talos_machine_secrets.cluster.client_configuration
  machine_configuration_input = data.talos_machine_configuration.control_plane[each.key].machine_configuration
  node                        = data.external.node_endpoint[each.key].result.ip
  endpoint                    = data.external.node_endpoint[each.key].result.ip
  # Dev needs every corrected bootstrap/network configuration applied now;
  # staging it would leave the running node on stale DNS until a later reboot.
  apply_mode = data.external.node_endpoint[each.key].result.existing == "true" ? "staged_if_needing_reboot" : "auto"

  on_destroy = {
    graceful = true
    reboot   = false
    reset    = false
  }

  depends_on = [var.vm_ready]
}

resource "talos_machine_configuration_apply" "worker" {
  for_each                    = var.worker_nodes
  client_configuration        = talos_machine_secrets.cluster.client_configuration
  machine_configuration_input = data.talos_machine_configuration.worker[each.key].machine_configuration
  node                        = data.external.worker_endpoint[each.key].result.ip
  endpoint                    = data.external.worker_endpoint[each.key].result.ip
  apply_mode                  = data.external.worker_endpoint[each.key].result.existing == "true" ? "staged_if_needing_reboot" : "auto"

  on_destroy = {
    graceful = true
    reboot   = false
    reset    = false
  }

  # Workers join an already-bootstrapped control plane; never re-bootstrap cp1.
  depends_on = [
    var.vm_ready,
    talos_machine_bootstrap.this,
  ]
}

resource "talos_machine_bootstrap" "this" {
  client_configuration = talos_machine_secrets.cluster.client_configuration
  node                 = values(var.control_plane_nodes)[0].ip_address
  endpoint             = values(var.control_plane_nodes)[0].ip_address
  depends_on           = [talos_machine_configuration_apply.control_plane]
}

resource "talos_cluster_kubeconfig" "this" {
  client_configuration = talos_machine_secrets.cluster.client_configuration
  node                 = values(var.control_plane_nodes)[0].ip_address
  endpoint             = values(var.control_plane_nodes)[0].ip_address
  depends_on           = [talos_machine_bootstrap.this]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.cluster.client_configuration
  endpoints            = [for node in values(var.control_plane_nodes) : node.ip_address]
  nodes                = [for node in values(var.control_plane_nodes) : node.ip_address]
}
