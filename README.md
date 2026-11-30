# TerraVixens

Terraform foundation for the Vixens platform. This repository owns infrastructure roots, reusable Terraform modules, Talos and Cilium provisioning paths, and the initial ArgoCD bootstrap that hands application delivery to GitOps.

It is not an application-manifest repository, an ArgoCD runtime console, an OpenBao lifecycle tool, or an operator runbook for destructive cluster actions.

## Mission and ownership boundary

TerraVixens establishes the infrastructure layer:

1. provision or connect to the Kubernetes platform described by a selected Terraform root;
2. install the infrastructure components selected by that root, including Talos/Cilium where that root declares them;
3. bootstrap ArgoCD and create the `vixens-app-of-apps` root Application when bootstrap is enabled;
4. hand application reconciliation to the GitOps repository configured on that Application.

The shared ArgoCD template at `terraform/manifests/argocd/root-app.yaml.tpl` renders a root Application with:

- repository URL from `git_repository_url`;
- revision from `git_branch`;
- path `argocd/overlays/${environment}`;
- destination namespace `argocd` on `https://kubernetes.default.svc`;
- automated prune and configurable self-heal.

The module default repository is `https://github.com/charchess/vixens-core.git`. This is the declared Terraform-to-Core handoff. TerraVixens does not declare direct Terraform selection of Infra, Fabric, or Perso. After the Core handoff, Core, then its GitOps topology toward Infra and the Fabric/Perso domains, remain owned and reviewed in their respective source repositories.

## Current environment targets

The repository contains several Terraform roots, but a directory is not proof that its deployment contract is active. The current target classification is:

| Environment | Current target | Documentation rule |
| --- | --- | --- |
| `dev` | K3d in a VM | The active development target. `dev-k3s` / madoka is an operator instantiation for this development target, not the purpose of TerraVixens. |
| `staging` | N/A — not provisioned | Do not presume an active root or deployment contract from the presence of `terraform/environments/staging`. |
| `test` | N/A — not provisioned | Do not presume an active root or deployment contract from the presence of `terraform/environments/test`. |
| `prod` | Talos on physical infrastructure | Production target; state, credentials, promotion, and runtime confirmation remain separately controlled. |

This classification is intentionally global and comes before any operator example. It does not grant permission to provision a target or to run Terraform against it.

## Repository map

```text
terraform/
├── base/                  historical direct Talos/Cilium assembly
├── environments/          runnable Terraform roots
│   ├── dev/               standard environment root
│   ├── test/              standard environment root
│   ├── staging/           standard environment root
│   ├── prod/              standard environment root
│   ├── dev-k3d/           local K3d-oriented root
│   └── dev-k3s/           existing-K3s-API bootstrap root
├── manifests/
│   ├── argocd/            root Application template
│   └── cilium/            environment-specific Cilium manifests
└── modules/
    ├── shared/            common versions, labels, network and defaults
    ├── talos/             Talos cluster resources and generated access data
    ├── cilium/            Cilium installation and configuration
    ├── argocd/            ArgoCD bootstrap and GitOps handoff
    └── environment/       standard composition of shared, Talos, Cilium and ArgoCD

docs/                      architecture, lifecycle, ownership and validation material
scripts/                   API readiness, Talos rollout/reset/version and CSR helpers
TESTING.md                 recorded testing matrix and known gaps
```

## Source navigation

- [Terraform roots](terraform/environments/)
- [Reusable Terraform modules](terraform/modules/)
- [ArgoCD root Application template](terraform/manifests/argocd/root-app.yaml.tpl)
- [Repository documentation](docs/)

## Terraform roots and state isolation

| Root | Composition | Declared state model | Primary outputs |
| --- | --- | --- | --- |
| `terraform/environments/dev` | `modules/environment` | S3 backend for dev | endpoint, kubeconfig path, talosconfig path, ArgoCD URL |
| `terraform/environments/test` | `modules/environment` | S3 backend for test | endpoint, kubeconfig path, talosconfig path, ArgoCD URL |
| `terraform/environments/staging` | `modules/environment` | S3 backend for staging | endpoint, kubeconfig path, talosconfig path, ArgoCD URL |
| `terraform/environments/prod` | `modules/environment` | S3 backend for prod | endpoint, kubeconfig path, talosconfig path, ArgoCD URL |
| `terraform/environments/dev-k3d` | direct Cilium and ArgoCD modules | root-specific local tooling configuration | root-specific runtime artifacts |
| `terraform/environments/dev-k3s` | existing K3s API plus `modules/argocd` | local `state/terraform.tfstate` | environment, selected storage class, bootstrap flag |

Each standard environment declares a separate backend bucket. `dev-k3s` deliberately uses runner-local state and documents that state as belonging to the Lab VM that owns that target. A state file is an ownership boundary: do not run concurrent operators against the same root/state, copy state between environments, or infer that a local `dev-k3s` state governs a standard environment.

This README intentionally does not repeat backend credentials or other sensitive values from source. Production backend credentials are documented in source as runtime-injected. Any legacy non-production backend configuration must be treated as sensitive source material rather than copied into documentation, tickets, logs, examples, or shell history.

## Inputs and generated material

Classify inputs before running Terraform.

### Versioned configuration

Versioned Terraform configuration includes root `*.tf` files, module definitions, ArgoCD and Cilium templates, lockfiles, and reviewed environment configuration such as node, network, ArgoCD, and Git revision settings. The standard roots accept environment name, Talos cluster configuration, node maps, rollout controls, Cilium configuration, ArgoCD configuration, network configuration, and artifact paths.

### Local or runner-owned material

Generated kubeconfig/talosconfig files, state files, runtime provider access, and local operator settings are not interchangeable repository configuration. Paths exported by the standard roots are operational outputs, not content to commit.

`terraform/environments/dev/.envrc.example` and `terraform/environments/dev-k3s/dev-k3s.tfvars.example` are examples only. They do not authorize applying any root or replace the root-specific preconditions.

### Sensitive material

Kubeconfig, Talos client configuration, generated Talos access data, backend authentication, and an OpenBao bootstrap token are sensitive. The Talos module marks its kubeconfig, talosconfig, machine configuration, and Kubernetes client credential outputs sensitive.

The ArgoCD module requires `openbao_bootstrap_token_path` to identify an ignored YAML file outside Git with `stringData.token`. The module validates that the file exists and contains a non-empty token before bootstrap. TerraVixens does not store token values in this repository and this contract does not initialize, unseal, or otherwise manage the OpenBao service lifecycle.

## Bootstrap contract and non-sensitive outputs

The standard environment roots expose these non-sensitive operational references:

- `cluster_endpoint`
- `kubeconfig_path`
- `talosconfig_path`
- `argocd_url`

`dev-k3s` exposes:

- `environment`
- `storage_class_name`
- `bootstrap_enabled`

There is no Terraform output channel that sends application configuration into Core. The actual Terraform-to-Core contract is the rendered ArgoCD root Application. Core then owns the GitOps source topology; runtime application behavior must be qualified through the appropriate downstream source review and runtime gate, not inferred from Terraform outputs.

## Boundaries and prohibited changes

TerraVixens may define the selected infrastructure root, its providers, state boundary, bootstrap components, and the root Application handoff. It must not be used to silently change:

- Core, Infra, Fabric, or Perso GitOps manifests and ownership;
- application images, workloads, persistent volumes, or application secrets;
- ArgoCD reconciliation, promotion, sync, or runtime state;
- OpenBao initialization, unseal, token values, or secret payloads;
- CI workflows, required checks, repository permissions, or merge rules without their designated owners;
- a production state backend through an example intended for a different root.

A plan or local validation is source/infrastructure evidence, not proof of a successful ArgoCD reconciliation or application runtime state. Runtime observation and promotion remain separate gates.

## Operator lifecycle

Read the root-specific variables, backend, provider configuration, and linked documentation before any Terraform operation. At minimum:

1. select exactly one root and its corresponding state owner;
2. supply access material through the approved runtime path, never through committed values or copied output;
3. review `terraform validate` and the plan for that root before an authorized apply;
4. use `docs/terraform-bootstrap-and-lifecycle-contract.md`, `docs/kubernetes-upgrade-ownership.md`, `docs/lifecycle-stories.md`, and `TESTING.md` for lifecycle constraints, known limits, and required operational evidence;
5. stop at the Terraform-to-Core handoff and route application topology, promotion, and runtime confirmation to their owning GitOps and operations gates.

`docs/README.md`, `docs/architecture.md`, `docs/hardware-inventory.md`, `docs/validation-plan-dev-cluster.md`, and `docs/infrastructure-review-report.md` provide additional repository context. The scripts in `scripts/` support Kubernetes API readiness, Talos lifecycle work, and CSR handling; their presence is not blanket authorization to execute them against a target.

## Example operator path: existing K3s API (`dev-k3s` / madoka)

`terraform/environments/dev-k3s` is an example for a pre-existing K3s API; it does not provision a VM, Talos nodes, NAS, or a CSI driver.

Its providers use a runtime-supplied K3s kubeconfig. `bootstrap_enabled` defaults to `false`, so the bootstrap resources are not selected until it is explicitly enabled. When enabled, the root checks the K3s API, declares four local-path storage contract names, and invokes the ArgoCD module toward the configured Core dev overlay.

This root uses the CNI already integrated with K3s. It does not install Cilium, and it does not guarantee Cilium or production NetworkPolicy parity. Its `storage-rwx-*` names are documented as single-host local emulation rather than portable or highly available RWX storage. See `terraform/environments/dev-k3s/README.md` and `terraform/environments/dev-k3s/dev-k3s.tfvars.example` for its bounded, non-secret interface.

## Definition of done for a TerraVixens change

A TerraVixens source change is ready for independent review only when:

- the changed root/module/template and its ownership boundary are explicit;
- changed files do not include unrelated GitOps applications, runtime state, secret values, CI/workflows, or promotion controls unless separately authorized;
- the relevant Terraform/static checks and `git diff --check` have been run and their actual results are recorded;
- state ownership and sensitive/local input handling are documented for the affected root;
- the ArgoCD handoff target and revision behavior are preserved or deliberately reviewed;
- any post-merge reconciliation, promotion, or runtime proof is named as a separate owner and gate.

## Further reading

- [Terraform bootstrap and lifecycle contract](docs/terraform-bootstrap-and-lifecycle-contract.md)
- [Kubernetes upgrade ownership](docs/kubernetes-upgrade-ownership.md)
- [Lifecycle stories](docs/lifecycle-stories.md)
- [Platform user stories](docs/user-stories-platform.md)
- [Architecture](docs/architecture.md)
- [Dev-cluster validation plan](docs/validation-plan-dev-cluster.md)
- [Testing matrix](TESTING.md)
