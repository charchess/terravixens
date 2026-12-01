# Environment topology transition

## Canonical identities

TerraVixens currently exposes exactly two runnable environment identities:

- `terraform/environments/dev`: the selected development implementation, Talos
  on the isolated development Proxmox host.
- `terraform/environments/prod`: the unchanged production root.

`test` and `staging` are reserved names only. They have no Terraform root,
backend, state, deployment contract, or runtime target until separately added.

## Source transition

The Proxmox Talos implementation formerly located at
`terraform/environments/dev-talos-proxmox` is now `terraform/environments/dev`.
Its local state path remains `state/terraform.tfstate`, now relative to the
canonical `dev` root. The capacity/right-sizing and isolated VLAN 111 changes
from the unmerged PR #61 are included in the canonical root.

`terraform/environments/dev-k3d`, `terraform/environments/dev-k3s`, and the
old generic `dev` implementation are retired source paths. They are not
alternative environment identities and must not be recreated as permanent
roots. Their historical definitions remain available in Git history.

## Runtime and state safety

This is a source-only transition. No `terraform init`, plan, apply, destroy,
import, state move, or Proxmox operation was run. There is no live Proxmox VM
for this implementation.

Do not copy, move, or delete any pre-existing state automatically:

1. Before a future approved dev deployment, the state owner must inspect whether
   a local state file exists for the retired `dev-talos-proxmox`, `dev-k3d`, or
   `dev-k3s` roots.
2. If no relevant state exists, initialize and plan only the canonical
   `terraform/environments/dev` root with reviewed dev-only inputs.
3. If legacy state exists, classify every address and select an explicit,
   reviewed handoff: retain it as historical evidence, remove only addresses
   proven absent, or perform a declarative migration. Never copy state between
   implementations or into `prod`.
4. If a legacy runtime target exists, reconcile or retire it under a separately
   approved runtime change before creating a replacement. This repository change
   grants no deletion or apply authority.

## Retirement notes

- **`dev-k3d`**: retired because K3d is not the selected canonical development
  implementation. Its removed root and test are intentionally documented here,
  not silently treated as deleted runtime state.
- **`dev-talos-proxmox`**: retired as a public path because its implementation
  is the canonical `dev` root, not a second environment. Use the canonical path
  for all future reviewed source work and preserve any legacy local state for
  owner classification.
- **`dev-k3s`**: retired as a parallel bootstrap implementation. It may be
  revisited only as an explicitly selected implementation behind canonical
  `dev`, never as an independent environment identity.

`prod` was not changed by this transition.
