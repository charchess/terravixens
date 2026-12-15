#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_file="$repo_root/terraform/environments/dev/main.tf"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# Fresh Talos dev must resolve the stable Infra hostname to the private
# OpenBao listener reachable from its VLAN, not to the production L2 VIP.
grep -Eq 'openbao_backend[[:space:]]*=[[:space:]]*"https://openbao\.truxonline\.com"' "$source_file" || fail 'OPENBAO_BACKEND contract missing'
grep -Fq 'OPENBAO_BACKEND = local.openbao_backend' "$source_file" || fail 'Terraform does not inject OPENBAO_BACKEND'
grep -Fq 'openbao_backend_dns_override' "$source_file" || fail 'optional OpenBao DNS override tuple missing'
grep -Fq 'address  = "192.168.200.69"' "$source_file" || fail 'reachable private OpenBao address missing'
grep -Fq 'hosts {' "$source_file" || fail 'CoreDNS hosts override missing'
grep -Fq '${local.openbao_backend_dns_override.address} ${local.openbao_backend_dns_override.hostname}' "$source_file" || fail 'CoreDNS hosts record not derived from tuple'
# `hosts {}` at Corefile top level is parsed as a distinct `hosts.` server zone.
# The override must instead be a plugin inside the root `.:53` server block.
root_line="$(grep -nE '^[[:space:]]*\.:53 \{' "$source_file" | head -n1 | cut -d: -f1)"
hosts_line="$(grep -nE '^[[:space:]]*hosts \{' "$source_file" | head -n1 | cut -d: -f1)"
[[ -n "$root_line" && -n "$hosts_line" && "$hosts_line" -gt "$root_line" ]] || fail 'CoreDNS hosts override is not inside root .:53 server block'
grep -Fq 'sha256(jsonencode(local.openbao_backend_dns_override))' "$source_file" || fail 'DNS tuple does not trigger bootstrap replacement'
! grep -Fq '192.168.111.69 openbao.truxonline.com' "$source_file" || fail 'unreachable production VIP leaked into dev override'

echo 'PASS: dev CoreDNS pins OpenBao Infra to its reachable private listener'
