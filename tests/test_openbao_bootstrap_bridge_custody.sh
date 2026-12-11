#!/usr/bin/env bash
# Static, offline custody contract for the Terraform-owned OpenBao bridge.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
need() { grep -Fq -- "$2" "$1" || fail "missing '$2' in ${1#"$ROOT/"}"; }

ARG="$ROOT/terraform/modules/argocd/main.tf"
DOC="$ROOT/docs/terraform-bootstrap-and-lifecycle-contract.md"
PROD_BACKEND="$ROOT/terraform/environments/prod/backend.tf"

need "$ARG" 'resource "kubernetes_secret_v1" "openbao_token"'
need "$ARG" 'name      = "openbao-token"'
need "$ARG" 'namespace = kubernetes_namespace.external_secrets.metadata[0].name'
need "$ARG" 'token = local.openbao_bootstrap_token'
need "$ARG" 'prevent_destroy = true'
need "$ARG" 'local.openbao_bootstrap_token != ""'
need "$ARG" 'wait_for_service_account_token = false'
need "$PROD_BACKEND" 'backend "s3"'
! grep -Fq 'backend "local"' "$PROD_BACKEND" || fail "production backend must not be local"

need "$DOC" 'Terraform is the sole declarative owner of `external-secrets/openbao-token` key `token`.'
need "$DOC" 'The value must not be committed, emitted as an output, logged,'
need "$DOC" 'placed in tfvars, or rendered into a Git manifest.'
need "$DOC" 'backend, encryption, lock, least-privilege ACLs, and retention/versioning'
need "$DOC" 'Platform admission control remains a dependency outside this repository.'

python3 - "$ROOT" <<'PYTHON'
import pathlib, re, subprocess, sys
root = pathlib.Path(sys.argv[1])
files = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z"], text=False).split(b"\0")
paths = [root / p.decode() for p in files if p]
rel = [p.relative_to(root).as_posix() for p in paths]
errors = []

for name in rel:
    if name.startswith('.secrets/') or name.endswith('.tfstate') or '.tfstate.' in name or name.endswith('.tfplan') or name == 'tfplan':
        errors.append(f'sensitive state/plan tracked: {name}')
    if name.endswith('.tfvars') and not name.endswith('.tfvars.example'):
        errors.append(f'real tfvars tracked: {name}')

for p, name in zip(paths, rel):
    if p.suffix in {'.yaml', '.yml'}:
        text = p.read_text(encoding='utf-8')
        if re.search(r'(?m)^kind:\s*Secret\s*$', text) and re.search(r'(?m)^\s*name:\s*openbao-token\s*$', text):
            errors.append(f'GitOps Secret manifest must not own openbao-token: {name}')

terraform = "\n".join(p.read_text(encoding='utf-8') for p in paths if p.suffix == '.tf')
if len(re.findall(r'resource\s+"kubernetes_secret_v1"\s+"openbao_token"', terraform)) != 1:
    errors.append('Terraform must declare exactly one kubernetes_secret_v1.openbao_token owner')
if re.search(r'(?m)^\s*token\s*=\s*[\"\'][^\"\']+[\"\']', terraform):
    errors.append('literal token value in Terraform is forbidden')
if re.search(r'(?s)resource\s+\"(?:kubectl_manifest|kubernetes_manifest)\"\s+\"[^\"]+\"\s*\{(?:(?!\nresource\s+\").)*?openbao-token', terraform):
    errors.append('GitOps-style Terraform manifest must not adopt openbao-token')
for alias in ('openbao_secret_name', 'openbao_secret_namespace', 'openbao_token_key', 'openbao_bootstrap_secret'):
    if alias in terraform:
        errors.append(f'dynamic or alias bridge identity is forbidden: {alias}')
for output in paths:
    if output.name == 'outputs.tf' and 'openbao' in output.read_text(encoding='utf-8').lower():
        errors.append(f'OpenBao bridge must not be exported: {output.relative_to(root)}')

if errors:
    raise SystemExit('\n'.join(errors))
PYTHON

printf 'PASS: OpenBao bootstrap bridge custody contract\n'
