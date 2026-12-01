# TerraVixens

Terraform foundation for the Vixens platform. This repository owns
infrastructure roots, reusable Terraform modules, Talos and Cilium provisioning
paths, and the initial ArgoCD bootstrap that hands application delivery to
GitOps. It is not an application-manifest repository, an ArgoCD runtime
console, or an OpenBao lifecycle tool.

## Canonical environment topology

Only these Terraform environment identities are currently runnable:

| Environment | Current target | State model |
| --- | --- | --- |
| `dev` | Talos on the isolated development Proxmox host | local to `terraform/environments/dev` |
| `prod` | Talos on physical infrastructure | existing production backend |

`test` and `staging` are reserved for future use. They are not current roots or
deployment contracts. The selected dev implementation is the canonical
[`terraform/environments/dev`](terraform/environments/dev/) root; it is not a
parallel `dev-talos-proxmox` environment.

See [the environment topology transition](docs/environment-topology-transition.md)
for retirement notes for `dev-k3d`, `dev-k3s`, and `dev-talos-proxmox`, plus the
required state-owner review before any runtime change.

## Repository map

```text
terraform/
├── environments/
│   ├── dev/               canonical development root (Proxmox Talos)
│   └── prod/              production root
├── manifests/             ArgoCD and Cilium templates
└── modules/               reusable Terraform modules

docs/                      lifecycle, ownership, and transition records
scripts/                   readiness and Talos lifecycle helpers
```

## Terraform-to-GitOps boundary

The shared ArgoCD template renders `vixens-app-of-apps` from the configured
repository URL, revision, and `argocd/overlays/${environment}` path. The module
default repository is `https://github.com/charchess/vixens-core.git`.
TerraVixens does not directly select Infra, Fabric, or Perso, and it must not be
used to alter application manifests, runtime reconciliation, OpenBao lifecycle,
or production state through development configuration.

## Source-only safety

A source validation is not authority to operate infrastructure. Read the
root-specific README and variables before a separately approved Terraform
operation; use runtime-injected credentials and ignored sensitive inputs only.
The canonical dev root has an explicit `deployment_enabled` gate, local state,
and no approved runtime action implied by this repository change.

## Further reading

- [Canonical dev root](terraform/environments/dev/README.md)
- [Environment topology transition](docs/environment-topology-transition.md)
- [Terraform bootstrap and lifecycle contract](docs/terraform-bootstrap-and-lifecycle-contract.md)
- [Kubernetes upgrade ownership](docs/kubernetes-upgrade-ownership.md)
- [Testing matrix](TESTING.md)
