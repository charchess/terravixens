#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source_file="${SOURCE_FILE:-${root}/terraform/modules/argocd/main.tf}"

grep -Fq 'OpenBao bootstrap token file is required and must contain a non-empty stringData.token outside Git' "${source_file}"
grep -Fq 'openbao_bootstrap_token = try(' "${source_file}"
grep -Fq 'prevent_destroy = true' "${source_file}"

# Diagnostics and validation/precondition expressions must not render the runtime
# path. A path can disclose host layout and makes the error non-stable.
if python3 - "${source_file}" <<'PYTHON'
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text()
for kind, body in re.findall(r'\b(precondition|validation)\s*\{([^{}]*)\}', text, re.DOTALL):
    if 'openbao_bootstrap_token_path' in body:
        raise SystemExit(f'{kind} block references openbao_bootstrap_token_path')

for line in text.splitlines():
    if 'error_message' in line and 'openbao_bootstrap_token_path' in line:
        raise SystemExit('error_message references openbao_bootstrap_token_path')
PYTHON
then
  :
else
  printf 'FAIL: OpenBao diagnostics or validation expose the runtime path.\n' >&2
  exit 1
fi

printf 'PASS: OpenBao bootstrap input error is actionable and path-stable.\n'
