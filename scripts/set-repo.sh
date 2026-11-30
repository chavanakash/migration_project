#!/usr/bin/env bash
# Replace the YOUR_GH_USER placeholder with your GitHub username in the
# Argo CD Applications, Helm values and Terraform, so Argo CD pulls from your fork
# and the cluster pulls your image from ghcr.io.
set -euo pipefail
[[ $# -eq 1 ]] || { echo "usage: $0 <github-username>"; exit 1; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USER_LC=$(echo "$1" | tr '[:upper:]' '[:lower:]')   # ghcr.io requires lowercase

grep -rl YOUR_GH_USER "$ROOT/argocd" "$ROOT/helm" "$ROOT/terraform" 2>/dev/null | while read -r f; do
  sed -i '' "s|YOUR_GH_USER|$USER_LC|g" "$f"
  echo "updated ${f#$ROOT/}"
done
