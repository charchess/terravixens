# Isolated Proxmox dev Talos

This root creates a production-shaped but isolated development cluster only on
`https://192.168.199.252:8006/api2/json`, node `proxmox`, with a management
NIC on `vmbr0` VLAN 208 and one isolated internal trunk on `vmbr111` VLAN 111.

## Capability contract

- State is local at `state/terraform.tfstate`; it has no production backend.
- Runtime disks are **always** on the `data` datastore. `local` is accepted only
  for an already-uploaded Talos installer ISO (`local:iso/*.iso`).
- The Proxmox provider token is read at runtime from
  `kv/personas/electra/proxmox-dev` into `PROXMOX_VE_API_TOKEN`; no provider
  credential is a Terraform variable, file, output, or state value.
- Exactly one Talos control plane is created, with 2 vCPUs and 4096 MiB RAM to
  leave safe capacity on the 7.6 GiB physical dev host. This is a deliberately
  non-HA development topology. Cilium is installed with
  kube-proxy replacement and without L2 announcements or external IPs.
- The second guest NIC is a VLAN 111 trunk on portless `vmbr111`. Talos creates
  the `eth1.111` interface in `172.20.111.0/24` with no gateway or routes; it
  must not be connected to the UDM or any physical Proxmox port.
- Argo CD is seeded after Cilium and CoreDNS are ready, then creates only
  `https://github.com/charchess/vixens-core.git:main#argocd/overlays/dev`.
- Dev excludes Infra, Perso, Fabric, Proxmox production, TrueNAS production/CSI,
  and the ServiceMonitor CRD-dependent dev resources.

## Preconditions

1. Upload a compatible Talos installer ISO to `local:iso/` on the dev Proxmox
   host. No ISO is currently present; Terraform does not download/import media.
2. Reserve one unique `192.168.199.0/24` DHCP delivery address and final static
   address, one `172.20.111.0/24` internal address, and a non-conflicting VM
   ID/MAC. Confirm `vmbr0` remains VLAN-aware and `vmbr111` is VLAN-aware with
   no physical ports or host address.
3. Create an ignored, mode-0600 dev-only OpenBao bootstrap-token YAML file with
   `stringData.token`; do not reuse production material.
4. Retrieve the scoped Proxmox token only in the process environment.

## Review/apply

```sh
terraform init -reconfigure -input=false
terraform validate
terraform plan -input=false -lock=true -out=dev-talos-proxmox.tfplan \
  -var-file=/protected/dev-talos-proxmox.tfvars \
  -var='deployment_enabled=true'
terraform show -json dev-talos-proxmox.tfplan > /protected/dev-talos-proxmox-plan.json
```

Review the complete JSON allowlist before an approved apply. Expected initial
creates are: one `proxmox_virtual_environment_vm.talos_control_plane`, Talos
secrets/configuration/bootstrap/kubeconfig, two protected local runtime files,
Cilium Helm/CRD resources, Argo bootstrap resources, and the Core-only root
Application. No action may address another Proxmox endpoint, a remote Terraform
backend, TrueNAS/CSI, or an Infra/Perso/Fabric root.
