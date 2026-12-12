# Production bootstrap contract

This source-only contract defines the production bootstrap boundary. It does not
perform `terraform init`, plan, apply, state mutation, runtime reconciliation,
or secret handling.

## Core source

The production Terraform root renders exactly one Argo root Application source:

- repository: `https://github.com/charchess/vixens-core.git`
- revision: `prod-stable`
- path: `argocd/overlays/prod`

`main`, `dev-latest`, `argocd/overlays/dev`, and direct application pointers to
Infra, Perso, or Fabric are not production root alternatives. Promotion and
rollback move the Core `prod-stable` channel to an already qualified immutable
`prod-v…` reference; they do not rewrite this Terraform root.

## Bootstrap ownership

Terraform installs the Cilium engine but production passes no Terraform Cilium
L2 pool or announcement-policy input. The legacy `kubectl_manifest` resources
remain in the module as an inventory only; their existing state must be
reviewed and migrated explicitly before any ownership handoff. Core is the
GitOps owner of `CiliumLoadBalancerIPPool` and `CiliumL2AnnouncementPolicy`.

Terraform's CoreDNS bootstrap is a one-shot `terraform_data` execution marker,
not a Terraform ConfigMap resource. Its destroy path is empty: turning the
bootstrap off does not delete `kube-system/coredns`; Core/Argo owns it after
handoff.

The legacy `terraform/base` directory remains present and is explicitly
inventoried by `tests/test_prod_bootstrap_contract.sh`. This PR neither deletes
it nor reactivates it.

## Destructive paths

Argo pre-destroy cleanup is disabled by default. A destroy path fails before any
`kubectl delete` unless a separately reviewed break-glass source change enables
it. The exception procedure, fresh plan, inventory, approval, and runtime
execution are outside this PR.

## OpenBao bootstrap bridge

Terraform remains the unique owner of `external-secrets/openbao-token`, key
`token`. Its runtime-only value is not in Git. The existing production imports
remain unchanged; Core/Argo references the bridge only through `tokenSecretRef`,
and Infra owns only consuming `ExternalSecret` resources.

## Outputs

`cluster_endpoint`, `argocd_url`, and the Core source tuple are non-secret
operational contracts. `kubeconfig_path`, `talosconfig_path`, `talos_cluster`,
`cilium`, and `argocd` are retained for unknown local/bootstrap consumers but
are deprecated from any public or inter-repository contract. They must not be
propagated into GitOps, CI artifacts, or downstream repositories.
