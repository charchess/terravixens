#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_file="$repo_root/terraform/environments/dev/main.tf"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# Fresh Talos dev must resolve its dedicated OpenBao hostname to the private
# listener reachable from its VLAN, never to a production OpenBao endpoint.
grep -Eq 'openbao_backend[[:space:]]*=[[:space:]]*"https://openbao\.dev\.truxonline\.com"' "$source_file" || fail 'OPENBAO_BACKEND contract missing'
grep -Fq 'OPENBAO_BACKEND = local.openbao_backend' "$source_file" || fail 'Terraform does not inject OPENBAO_BACKEND'
grep -Fq 'openbao_backend_dns_override' "$source_file" || fail 'optional OpenBao DNS override tuple missing'
grep -Fq 'address  = "192.168.208.220"' "$source_file" || fail 'reachable dev OpenBao address missing'
grep -Fq 'hosts {' "$source_file" || fail 'CoreDNS hosts override missing'
grep -Fq '${local.openbao_backend_dns_override.address} ${local.openbao_backend_dns_override.hostname}' "$source_file" || fail 'CoreDNS hosts record not derived from tuple'
# `hosts {}` at Corefile top level is parsed as a distinct `hosts.` server zone.
# The override must instead be a plugin inside the root `.:53` server block.
root_line="$(grep -nE '^[[:space:]]*\.:53 \{' "$source_file" | head -n1 | cut -d: -f1)"
hosts_line="$(grep -nE '^[[:space:]]*hosts \{' "$source_file" | head -n1 | cut -d: -f1)"
[[ -n "$root_line" && -n "$hosts_line" && "$hosts_line" -gt "$root_line" ]] || fail 'CoreDNS hosts override is not inside root .:53 server block'
grep -Fq 'sha256(jsonencode(local.openbao_backend_dns_override))' "$source_file" || fail 'DNS tuple does not trigger bootstrap replacement'
! grep -Eq 'openbao_backend[[:space:]]*=[[:space:]]*"https://openbao\.truxonline\.com"|address[[:space:]]*=[[:space:]]*"192\.168\.(200\.69|111\.69)"' "$source_file" || fail 'production OpenBao endpoint leaked into dev override'
grep -Eq 'address[[:space:]]*=[[:space:]]*"192\.168\.208\.220"' "$source_file" || fail 'dev TrueNAS management listener is not pinned'

echo 'PASS: dev CoreDNS pins OpenBao Infra to its reachable private listener'
