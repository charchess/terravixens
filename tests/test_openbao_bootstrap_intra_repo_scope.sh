#!/usr/bin/env bash
# Scope guard for the source-only OpenBao bridge custody change.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
need() { grep -Fq -- "$2" "$1" || fail "missing '$2' in ${1#"$ROOT/"}"; }

IMPORTS="$ROOT/terraform/environments/prod/imports.tf"
ARG="$ROOT/terraform/modules/argocd/main.tf"
DOC="$ROOT/docs/terraform-bootstrap-and-lifecycle-contract.md"
need "$IMPORTS" 'to = module.environment.module.argocd.kubernetes_namespace.external_secrets'
need "$IMPORTS" 'id = "external-secrets"'
need "$IMPORTS" 'to = module.environment.module.argocd.kubernetes_secret_v1.openbao_token'
need "$IMPORTS" 'id = "external-secrets/openbao-token"'
need "$ARG" 'resource "kubernetes_secret_v1" "openbao_token"'
need "$ARG" 'token = local.openbao_bootstrap_token'
need "$ARG" 'prevent_destroy = true'
need "$DOC" 'Future platform controls are dependencies, not claims satisfied by this PR.'

python3 - "$ROOT" <<'PYTHON'
import pathlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
base = subprocess.check_output(['git', '-C', str(root), 'merge-base', 'HEAD', 'origin/main'], text=True).strip()
changed = set(subprocess.check_output(['git', '-C', str(root), 'diff', '--name-only', base, 'HEAD'], text=True).splitlines())
allowed = {
    'docs/terraform-bootstrap-and-lifecycle-contract.md',
    'terraform/modules/argocd/main.tf',
    'terraform/modules/argocd/variables.tf',
    'tests/test_openbao_bootstrap_bridge_custody.sh',
    'tests/test_openbao_bootstrap_contract.sh',
    'tests/test_openbao_bootstrap_guidance.sh',
    'tests/test_openbao_bootstrap_intra_repo_scope.sh',
}
unexpected = sorted(changed - allowed)
if unexpected:
    raise SystemExit('unexpected bridge-scope paths: ' + ', '.join(unexpected))
for preserved in [
    'terraform/environments/prod/imports.tf',
    'terraform/environments/prod/backend.tf',
    'terraform/environments/prod/providers.tf',
    'terraform/manifests/argocd/root-app.yaml.tpl',
]:
    result = subprocess.run(['git', '-C', str(root), 'diff', '--quiet', base, 'HEAD', '--', preserved])
    if result.returncode != 0:
        raise SystemExit('protected surface changed: ' + preserved)

terraform = '\n'.join(p.read_text() for p in root.rglob('*.tf'))
if terraform.count('resource "kubernetes_secret_v1" "openbao_token"') != 1:
    raise SystemExit('OpenBao bridge must retain exactly one Terraform Secret writer')
if 'module.environment.module.argocd.kubernetes_secret_v1.openbao_token' not in (root / 'terraform/environments/prod/imports.tf').read_text():
    raise SystemExit('prod import must retain the canonical Terraform owner')
PYTHON

printf 'PASS: OpenBao bridge remains intra-repo, unique-owner, and dependency-honest\n'
