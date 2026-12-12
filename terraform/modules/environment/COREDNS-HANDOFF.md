# CoreDNS ownership handoff

Terraform uses `terraform_data.coredns_bootstrap` as a one-shot execution
marker while ArgoCD is unavailable. It does not track `kube-system/coredns` as
a Terraform manifest resource. Its upstreams remain private operator input:

```hcl
coredns_bootstrap = {
  enabled   = true
  upstreams = ["<private-upstream>"]
}
```

After Core/Argo has reconciled the runtime CoreDNS ConfigMap and runtime
qualification is complete, set `enabled = false` in private tfvars. The
`terraform_data` destroy path is intentionally empty: this removes only the
local execution marker and never deletes the runtime ConfigMap. Do not perform
state mutation as part of this handoff; any exceptional state operation needs a
separate approved procedure.