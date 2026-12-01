# Isolated Proxmox dev Talos

This root creates a production-shaped but isolated development cluster only on
`https://192.168.199.252:8006/api2/json`, node `proxmox`, bridge `vmbr0`.

## Capability contract

- State is local at `state/terraform.tfstate`; it has no production backend.
- Runtime disks are **always** on the `data` datastore. `local` is accepted only
  for an already-uploaded Talos installer ISO (`local:iso/*.iso`).
- The Proxmox provider token is read at runtime from
  `kv/personas/electra/proxmox-dev` into `PROXMOX_VE_API_TOKEN`; no provider
  credential is a Terraform variable, file, output, or state value.
- Exactly three Talos control planes are created. Cilium is installed with
  kube-proxy replacement and without L2 announcements or external IPs.
- Argo CD is seeded after Cilium and CoreDNS are ready, then creates only
  `https://github.com/charchess/vixens-core.git:main#argocd/overlays/dev`.
- Dev excludes Infra, Perso, Fabric, Proxmox production, TrueNAS production/CSI,
  and the ServiceMonitor CRD-dependent dev resources.

## Preconditions

1. Upload a compatible Talos installer ISO to `local:iso/` on the dev Proxmox
   host. No ISO is currently present; Terraform does not download/import media.
2. Reserve three unique `192.168.199.0/24` DHCP delivery addresses and three
   final static addresses, and choose non-conflicting VM IDs/MACs.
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
creates are: three `proxmox_virtual_environment_vm.talos_control_plane`, Talos
secrets/configuration/bootstrap/kubeconfig, two protected local runtime files,
Cilium Helm/CRD resources, Argo bootstrap resources, and the Core-only root
Application. No action may address another Proxmox endpoint, a remote Terraform
backend, TrueNAS/CSI, or an Infra/Perso/Fabric root.
