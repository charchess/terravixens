#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source_file="${root}/terraform/modules/argocd/main.tf"

grep -Fq 'OpenBao bootstrap token file is required and must contain a non-empty stringData.token outside Git' "${source_file}"
grep -Fq 'openbao_bootstrap_token = try(' "${source_file}"
grep -Fq 'prevent_destroy = true' "${source_file}"
printf 'PASS: OpenBao bootstrap input error is actionable.\n'
