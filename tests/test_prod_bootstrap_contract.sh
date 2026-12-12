#!/usr/bin/env bash
# Static contract for the source-only production bootstrap target.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
python3 - "$ROOT" <<'PYTHON'
from pathlib import Path
import sys

root = Path(sys.argv[1])
def text(path): return (root / path).read_text()
def require(haystack, needle, message):
    if needle not in haystack:
        raise SystemExit(f"FAIL: {message}: {needle}")
def block(source, marker):
    start = source.index(marker)
    depth = 0
    for index in range(start, len(source)):
        if source[index] == '{': depth += 1
        elif source[index] == '}':
            depth -= 1
            if depth == 0:
                return source[start:index + 1]
    raise SystemExit(f"FAIL: unclosed block {marker}")

prod_main = text('terraform/environments/prod/main.tf')
prod_vars = text('terraform/environments/prod/variables.tf')
prod_outputs = text('terraform/environments/prod/outputs.tf')
example = text('terraform/environments/prod/terraform.tfvars.example')
env_argocd = text('terraform/modules/environment/argocd.tf')
argocd_main = text('terraform/modules/argocd/main.tf')
argocd_vars = text('terraform/modules/argocd/variables.tf')
cilium_main = text('terraform/modules/cilium/main.tf')
coredns = text('terraform/modules/environment/coredns.tf')
coredns_doc = text('terraform/modules/environment/COREDNS-HANDOFF.md')
module_outputs = text('terraform/modules/environment/outputs.tf')

# Exact production Core source: no main/dev fallback is an allowed contract.
compact_prod_main = "".join(prod_main.split())
for needle in [
    'git_repository_url="https://github.com/charchess/vixens-core.git"',
    'git_branch="prod-stable"',
    'git_overlay_path="argocd/overlays/prod"',
    'cilium_l2=null',
]:
    require(compact_prod_main, needle, 'production root is not explicit')
for forbidden in ['"main"', 'argocd/overlays/dev', 'dev-latest']:
    if forbidden in prod_main + example:
        raise SystemExit(f'FAIL: production source contract contains forbidden fallback {forbidden}')
for needle in ['git_repository_url', 'git_overlay_path']:
    require(env_argocd, needle, 'environment does not pass explicit Core source')
require(argocd_main, 'overlay_path    = var.git_overlay_path', 'root app still derives overlay from environment')
require(argocd_vars, 'variable "git_overlay_path"', 'Argo module lacks explicit overlay input')

# Terraform runs Cilium's engine but the prod root must not own Core CRs.
require(cilium_main, 'resource "kubectl_manifest" "cilium_ip_pool"', 'legacy Cilium inventory was removed')
require(cilium_main, 'resource "kubectl_manifest" "cilium_l2_policy"', 'legacy Cilium inventory was removed')
require(coredns, 'resource "terraform_data" "coredns_bootstrap"', 'CoreDNS safe one-shot bootstrap is missing')
require(coredns, 'Its destroy path is intentionally empty', 'CoreDNS handoff is not destroy-safe')
require(coredns_doc, 'terraform_data.coredns_bootstrap', 'CoreDNS handoff documentation is stale')
if 'kubectl_manifest.coredns_bootstrap[0]' in coredns_doc:
    raise SystemExit('FAIL: CoreDNS handoff documentation still names removed manifest state')

# Destruction must fail closed before the destructive kubectl delete command.
require(argocd_vars, 'variable "allow_argocd_teardown"', 'Argo teardown guard input is absent')
teardown = block(argocd_main, 'resource "null_resource" "argocd_pre_destroy_cleanup" {')
require(teardown, 'allow_argocd_teardown = tostring(var.allow_argocd_teardown)', 'Argo teardown guard is not persisted for destroy')
require(teardown, 'ArgoCD teardown is disabled by default', 'Argo teardown is not fail-closed')
if teardown.index('ArgoCD teardown is disabled by default') > teardown.index('delete applications.argoproj.io'):
    raise SystemExit('FAIL: Argo teardown guard runs after delete')

# No deletion of legacy base; it remains explicitly inventoried.
for path in ['terraform/base/main.tf', 'terraform/base/argocd.tf', 'terraform/base/provider.tf', 'terraform/base/variables.tf', 'terraform/base/versions.tf', 'terraform/base/wait_for_k8s.tf']:
    if not (root / path).is_file():
        raise SystemExit(f'FAIL: legacy base missing: {path}')

# Keep sensitive/local operator outputs while clearly deprecating their public use.
for source, marker in [
    (prod_outputs, 'output "kubeconfig_path"'),
    (prod_outputs, 'output "talosconfig_path"'),
    (module_outputs, 'output "kubeconfig_path"'),
    (module_outputs, 'output "talosconfig_path"'),
    (module_outputs, 'output "talos_cluster"'),
    (module_outputs, 'output "cilium"'),
    (module_outputs, 'output "argocd"'),
]:
    require(block(source, marker), 'DEPRECATED', f'{marker} is not deprecated')
for marker in ['output "core_repo_url"', 'output "core_target_revision"', 'output "core_overlay_path"']:
    require(prod_outputs, marker, 'production Core source output missing')

# The checked-in example is a non-secret contract fragment.
compact_example = ''.join(example.split())
for needle in ['git_branch="prod-stable"', 'coredns_bootstrap={', 'enabled=false']:
    require(compact_example, needle, 'prod tfvars example missing contract')
if 'openbao_bootstrap_token' in example or 'token:' in example:
    raise SystemExit('FAIL: prod tfvars example contains OpenBao material')

print('PASS: production bootstrap target is explicit, handoff-safe, and source-only')
PYTHON
