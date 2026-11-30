#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_root="$root/terraform/environments/dev-k3d"

for required in main.tf providers.tf versions.tf variables.tf README.md; do
  test -f "$env_root/$required"
done

for retired in cluster networking gitops; do
  test ! -e "$env_root/$retired"
done

test ! -e "$root/scripts/dev-k3d"
test ! -e "$root/scripts/dev-k3d-apply.sh"

grep -Fq 'resource "k3d_cluster" "dev"' "$env_root/main.tf"
grep -Fq 'resource "local_sensitive_file" "kubeconfig"' "$env_root/main.tf"
grep -Fq 'filename             = local.kubeconfig_path' "$env_root/main.tf"
grep -Fq 'pathexpand("~/.secrets/vixens-dev/openbao-token.yaml")' "$env_root/main.tf"
grep -Fq '{ arg = "--kubelet-arg=feature-gates=KubeletInUserNamespace=true", nodeFilters = ["server:*", "agent:*"] },' "$env_root/main.tf"
grep -Fq 'hostPort = "6446"' "$env_root/main.tf"
grep -Fq 'resource "local_file" "k3s_resolv_conf"' "$env_root/main.tf"
grep -Fq 'k3s_resolv_conf_path         = abspath("${path.root}/.runtime/k3d-resolv.conf")' "$env_root/main.tf"
grep -Fq -- '--resolv-conf=/etc/k3d/resolv.conf' "$env_root/main.tf"
! grep -Fq 'resource "kubectl_manifest" "coredns"' "$env_root/main.tf"
grep -Fq 'variable "dns_upstreams"' "$env_root/variables.tf"
grep -Fq 'variable "k3d_subnet"' "$env_root/variables.tf"
grep -Fq 'default     = "172.30.0.0/16"' "$env_root/variables.tf"
grep -Eq 'subnet[[:space:]]*=[[:space:]]*var.k3d_subnet' "$env_root/main.tf"
grep -Fq 'k8s_service_host         = cidrhost(var.k3d_subnet, 2)' "$env_root/main.tf"
grep -Fq 'default     = ["192.168.200.69", "1.1.1.1"]' "$env_root/variables.tf"
! grep -R --include='*.tf' -q 'variable "kubeconfig_path"' "$env_root"

echo "PASS: dev-k3d is a single Terraform root with an internal kubeconfig"
