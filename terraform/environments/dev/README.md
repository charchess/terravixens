# Canonical development environment

`terraform/environments/dev` is the only development Terraform root. It
creates the selected implementation: one capacity-bounded Talos control plane
on the isolated development Proxmox host
`https://192.168.199.252:8006/api2/json`, node `proxmox`.

This source transition does not create, modify, import, destroy, or inspect
runtime resources. No development Proxmox VM exists at the time of this change.

## Capability contract

- State is local at `state/terraform.tfstate`; it has no production backend.
- Runtime disks are always on the `data` datastore. `local` is accepted only
  for an already-uploaded Talos installer ISO.
- The Proxmox provider token is read at runtime into `PROXMOX_VE_API_TOKEN`; no
  provider credential is a Terraform variable, file, output, or state value.
- Exactly one Talos control plane is created, with 2 vCPUs and 4096 MiB RAM to
  leave host headroom. This is a deliberately non-HA development topology.
- Exactly one VM vNIC attaches to VLAN-aware `vmbr0`. Its untagged/native path
  is VLAN 199, where an unconfigured Talos installer obtains DHCP and exposes
  insecure API port 50000. The same vNIC carries tagged VLANs 208 and 111.
  Talos applies the final static development address and default route on
  `eth0.208`, plus the route-free internal address on `eth0.111`. `vmbr111` and
  a second guest NIC are not dependencies of this root.
- The delivery IP is a dedicated native-VLAN-199 address used only for a fresh
  node. Terraform probes the final VLAN-208 API first, then falls back to the
  delivery IP to apply the first MachineConfig. No NoCloud seed or cidata drive
  is created.
- Cilium uses kube-proxy replacement without L2 announcements or external IPs.
- Argo CD is seeded after Cilium and CoreDNS are ready, then creates only
  `https://github.com/charchess/vixens-core.git:main#argocd/overlays/dev`.
- Dev excludes Infra, Perso, Fabric, Proxmox production, TrueNAS production/CSI,
  and ServiceMonitor CRD-dependent dev resources.

## Preconditions for a separately approved deployment

1. Upload a compatible Talos installer ISO to `local:iso/` on the dev Proxmox
   host. Terraform does not download or import installer media.
2. Reserve one DHCP delivery address in `192.168.199.0/24`, one final VLAN-208
   address in `192.168.208.0/24`, one VLAN-111 address in `172.20.111.0/24`,
   and a non-conflicting VM ID/MAC. Confirm `vmbr0` is VLAN-aware, presents
   native VLAN 199 to the guest, and permits tagged VLANs 208 and 111.
3. Create an ignored, mode-0600 dev-only OpenBao bootstrap-token YAML file with
   `stringData.token`; do not reuse production material.
4. Retrieve the scoped Proxmox token only in the process environment.

## Review command shape

```sh
terraform -chdir=terraform/environments/dev init -reconfigure -input=false
terraform -chdir=terraform/environments/dev validate
terraform -chdir=terraform/environments/dev plan -input=false -lock=true \
  -out=dev.tfplan -var-file=/protected/dev.tfvars \
  -var='deployment_enabled=true'
```

A runtime plan or apply is outside this source-only transition. Before any such
operation, follow [the environment transition record](../../../docs/environment-topology-transition.md)
and the [delivery bootstrap record](../../../docs/dev-talos-proxmox-delivery-bootstrap.md).

## Bounded destructive E2E reset

Run scripts/dev-e2e-reset.sh from Grenat only. It is a two-path lifecycle runner, not a generic terraform destroy wrapper.

- With a verified healthy private DEV API supplied by runner custody, it plans and, only with --execute, performs normal Terraform teardown.
- With an unavailable API, it refuses Terraform API-dependent destroy and receives its Proxmox endpoint, node, exact three-VM boundary and TLS trust material only from protected runner custody. It refuses hybrid VM states, proves the approved VM boundary absent before dropping only this root local state/cache, then creates and applies a fresh plan.

The default invocation is non-destructive and reports the selected path. Never use this runner for VM 9200, TrueNAS datasets, PVC backends, or partial-cluster recovery.
