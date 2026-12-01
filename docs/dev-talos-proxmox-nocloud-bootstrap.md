# Dev Talos Proxmox VLAN bootstrap dependency

## Scope

This is a source-only PR record for the canonical
`terraform/environments/dev` root. It changes neither a Proxmox VM nor any
Talos/cluster runtime object.

The dev VM has two guest-visible trunks:

- `net0` on `vmbr0` carries VLAN 208; Talos owns `eth0.208`, its static
  management address, default gateway, and DNS.
- `net1` on isolated, portless `vmbr111` carries VLAN 111; Talos owns
  `eth1.111` at `172.20.111.0/24` with no gateway or routes.

`net0` must not be assigned Proxmox `vlan_id = 208`: that produces an access
port while Talos expects to terminate the VLAN tag itself.

## First-boot dependency and fix

The Talos API is reachable only *after* Talos has applied the tagged
`eth0.208` configuration. A normal `talos_machine_configuration_apply` cannot
provide that first configuration because it requires the API it is meant to
make reachable.

The root now generates the same per-node MachineConfig used by the Talos
provider and uploads it as a mode-0600 Proxmox `local:snippets` NoCloud
`user-data` file. Proxmox creates its native `cidata` config drive at `ide2`,
while the required Talos **NoCloud** installer ISO remains at `ide3`. The local
NoCloud config drive is available at power-on without DHCP, an untagged
management network, a config web server, or Talos API access.

Only after Proxmox has created the VM with both media does the existing Talos
API reconciliation run. It addresses the node solely by the VLAN-208 address.
The source enforces this graph by passing VM IDs into the Talos module only as
the dependency for API resources; it does not make MachineConfig generation
depend on VM creation.

The NoCloud snippet contains Talos MachineConfig material. It is intentionally
sensitive and is visible only to Proxmox identities authorized for the snippet
datastore. It is not committed. The Proxmox `local` datastore must have
`snippets` content enabled, and the runner needs a process-only
`PROXMOX_VE_SSH_*` identity with only the SSH permissions needed to write that
mode-0600 snippet. Before an approved deployment, reviewers must verify those
permissions and that the NoCloud ISO is from the approved Talos Image Factory
schematic.

## Cross-repository boundary

TerraVixens owns VM/network/bootstrap delivery only. `vixens-core` owns the
post-Cilium dev catalog. Its `argocd/overlays/dev` must remain Core-only (no
Infra, Perso, or Fabric roots) and its Argo CD dev overlay must render without
`ServiceMonitor` resources, because this topology does not install the
corresponding CRD-dependent monitoring stack. This Terraform change does not
add or activate those applications.

## Approval and rollback

A real deployment still requires the existing explicit
`deployment_enabled=true` saved-plan review. Review the generated plan for the
expected one VM, two trunks, two CD-ROMs, and one uploaded seed ISO; do not
apply this change to a live VM as a networking migration.

Rollback for a later deployment is a source revert before any VM creation. A
VM already booted with a MachineConfig is a separate Talos lifecycle operation
and is not rolled back by changing this source.
