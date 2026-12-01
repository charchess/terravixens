# Canonical development environment

`terraform/environments/dev` is the only development Terraform root. It
creates the current selected implementation: one capacity-bounded Talos control
plane on the isolated development Proxmox host
`https://192.168.199.252:8006/api2/json`, node `proxmox`.

This source transition does not create, modify, import, destroy, or inspect
runtime resources. No development Proxmox VM exists at the time of this change.

## Capability contract

- State is local at `state/terraform.tfstate`; it has no production backend.
- Runtime disks are **always** on the `data` datastore. `local` is accepted only
  for an already-uploaded Talos installer ISO (`local:iso/*.iso`).
- The Proxmox provider token is read at runtime into `PROXMOX_VE_API_TOKEN`; no
  provider credential is a Terraform variable, file, output, or state value.
- Exactly one Talos control plane is created, with 2 vCPUs and 4096 MiB RAM to
  leave host headroom. This is a deliberately non-HA development topology.
- The management NIC is VLAN 208 on `vmbr0`. A second NIC is a VLAN 111 trunk
  on portless `vmbr111`; Talos creates `eth1.111` in `172.20.111.0/24` with no
  gateway or routes. It must not be connected to the UDM or a physical port.
- Cilium uses kube-proxy replacement without L2 announcements or external IPs.
- Argo CD is seeded after Cilium and CoreDNS are ready, then creates only
  `https://github.com/charchess/vixens-core.git:main#argocd/overlays/dev`.
- Dev excludes Infra, Perso, Fabric, Proxmox production, TrueNAS production/CSI,
  and ServiceMonitor CRD-dependent dev resources.

## Preconditions for a separately approved deployment

1. Upload a compatible Talos installer ISO to `local:iso/` on the dev Proxmox
   host. Terraform does not download or import media.
2. Reserve one unique management delivery/final address in `192.168.199.0/24`,
   one internal address in `172.20.111.0/24`, and a non-conflicting VM ID/MAC.
   Confirm `vmbr0` is VLAN-aware and `vmbr111` is VLAN-aware with no physical
   ports or host address.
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
operation, follow [the environment transition record](../../../docs/environment-topology-transition.md).
