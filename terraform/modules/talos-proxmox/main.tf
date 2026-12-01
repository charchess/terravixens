resource "talos_machine_secrets" "cluster" {}

locals {
  control_plane_patches = {
    for name, node in var.control_plane_nodes : name => join("\n---\n", [
      yamlencode({
        machine = {
          install = {
            disk  = "/dev/sda"
            image = var.talos_image
          }
          network = {
            interfaces = [{
              interface = var.network_interface
              dhcp      = false
              # net0 is a Proxmox trunk. Terminate management VLAN 208 in
              # Talos, rather than assigning net0 an untagged access VLAN.
              vlans = [{
                vlanId    = var.network_vlan_id
                addresses = ["${node.ip_address}/${var.network_prefix}"]
                routes = [{
                  network = "0.0.0.0/0"
                  gateway = var.network_gateway
                }]
              }]
              }, {
              # The Proxmox NIC is a VLAN 111 trunk. No route is configured on
              # this interface, so the test network has no UDM connectivity.
              interface = var.internal_interface
              dhcp      = false
              vlans = [{
                vlanId    = var.internal_vlan_id
                addresses = ["${node.internal_ip}/${var.internal_prefix}"]
                routes    = []
              }]
            }]
            nameservers = var.nameservers
          }
          kubelet = { extraArgs = { "node-ip" = node.ip_address } }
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
      }),
      yamlencode({ apiVersion = "v1alpha1", kind = "HostnameConfig", hostname = node.name, auto = "off" }),
    ])
  }
}

data "talos_machine_configuration" "control_plane" {
  for_each         = var.control_plane_nodes
  cluster_name     = var.cluster_name
  cluster_endpoint = var.cluster_endpoint
  machine_type     = "controlplane"
  machine_secrets  = talos_machine_secrets.cluster.machine_secrets
  talos_version    = var.talos_version
  config_patches   = [local.control_plane_patches[each.key]]
}

resource "talos_machine_configuration_apply" "control_plane" {
  for_each                    = var.control_plane_nodes
  client_configuration        = talos_machine_secrets.cluster.client_configuration
  machine_configuration_input = data.talos_machine_configuration.control_plane[each.key].machine_configuration
  node                        = each.value.ip_address
  endpoint                    = each.value.ip_address
  apply_mode                  = "auto"

  on_destroy = {
    graceful = true
    reboot   = false
    reset    = false
  }

  # The NoCloud seed config creates the tagged management interface before
  # this API reconciliation is attempted.
  depends_on = [var.vm_ready]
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
