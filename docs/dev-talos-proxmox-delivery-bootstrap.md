# Dev Talos Proxmox delivery bootstrap

## Scope

This source-only record covers the canonical `terraform/environments/dev` root.
It does not create or modify a Proxmox VM or a Talos/cluster runtime object.

The dev VM has one guest-visible NIC, `net0`, attached to VLAN-aware `vmbr0`:

- untagged/native traffic is VLAN 199, the first-boot Talos DHCP delivery
  network;
- tagged VLAN 208 becomes Talos `eth0.208`, holding the final development
  address, default route, and DNS;
- tagged VLAN 111 becomes Talos `eth0.111`, holding the internal address with
  no gateway or routes.

The root must not add `net1`, `vmbr111`, a Proxmox access VLAN, NoCloud media,
or a cidata drive. Talos—not Proxmox—terminates VLANs 208 and 111.

## First-boot delivery

The Talos installer on a fresh VM uses DHCP on native VLAN 199. Local manual
proof established DHCP delivery at `192.168.199.146` and an insecure Talos API
on port 50000. The dev node contract records that address as `delivery_ip`.

The Talos module uses the production delivery/final-identity pattern:

1. probe the final VLAN-208 API address on port 50000;
2. when it is unavailable, apply the generated MachineConfig via `delivery_ip`;
3. after the node moves to its final configuration, use the VLAN-208 address for
   bootstrap, kubeconfig, and later reconciliations.

This removes the circular NoCloud dependency while preserving a single explicit
first-boot delivery path. The delivery address is not a final management or
internal identity.

## Cross-repository boundary

TerraVixens owns VM/network/bootstrap delivery only. `vixens-core` owns the
post-Cilium dev catalog. Its `argocd/overlays/dev` must remain Core-only (no
Infra, Perso, or Fabric roots) and its Argo CD dev overlay must render without
`ServiceMonitor` resources, because this topology does not install the
corresponding CRD-dependent monitoring stack. This Terraform change does not
add or activate those applications.

## Approval and rollback

A real deployment still requires the existing explicit
`deployment_enabled=true` saved-plan review. Review the generated plan for one
VM, one NIC, one installer ISO, native VLAN-199 delivery, and VLAN 208/111
trunks. Do not apply this source change to an existing VM as a networking
migration.

Rollback for a later deployment is a source revert before VM creation. A VM
already booted with a MachineConfig is a separate Talos lifecycle operation and
is not rolled back by changing this source.
