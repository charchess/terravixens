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

## Platform contract surface

TerraVixens is replaceable infrastructure. A different implementation may
replace it when it supplies the same contract; Core and higher layers may
consume the contract without depending on Terraform, Talos, Proxmox, or the
implementation's private state.

### Inputs expected from the environment owner

- Environment-specific, non-secret infrastructure inputs: network, node and
  LoadBalancer allocation parameters.
- Runtime-injected infrastructure credentials and an OpenBao bootstrap token;
  none belongs in Git or in Terraform state committed to this repository.
- DNS resolution and egress sufficient for the Kubernetes nodes to reach the
  configured GitOps repository, OCI registries, and declared upstreams.
- An explicitly authorized Terraform operation. A source change alone never
  authorizes an apply or destroy.

### Outputs guaranteed to the GitOps consumer

After a successful root apply, TerraVixens provides:

- a reachable, ready Kubernetes API and Ready Talos nodes;
- Cilium networking, CoreDNS forwarding, and the environment's declared
  LoadBalancer allocation capability;
- the four development storage interfaces:
  `storage-rwo-delete`, `storage-rwo-retain`, `storage-rwx-delete`, and
  `storage-rwx-retain`;
- the namespaces and bootstrap token path required for External Secrets to
  consume OpenBao in the environment;
- an initialized Argo CD control plane and exactly one root Application,
  configured from `git_repository_url`, revision and
  `argocd/overlays/<environment>` path.

The root Application is the complete handoff surface. Any GitOps repository can
replace `vixens-core` when it provides a compatible overlay at that path and
assumes ownership of the resulting Application inventory. TerraVixens does not
need to know whether that consumer is Core, a successor GitOps repository, or
another compatible platform layer.

### Explicit non-contracts

TerraVixens does not provide application manifests, product workloads, tenant
state, runtime credentials, OpenBao lifecycle, application PVC data migration,
or a production promotion. Those responsibilities begin at the GitOps consumer
boundary.

### Acceptance and teardown

A consumer can qualify the contract through observable state, not Terraform
internals:

```text
Kubernetes /readyz = ok
Talos nodes        = Ready
Argo root          = Synced / Healthy
Declared storage classes and LoadBalancer capability are present
```

For the destructive dev lifecycle, TerraVixens removes Argo Applications before
its namespace, CRDs and VM. It waits for normal finalization, releases only
residual Application finalizers in the explicit dev teardown path, and verifies
that no Applications remain. This makes destroy completion a contract rather
than a manual recovery procedure.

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
