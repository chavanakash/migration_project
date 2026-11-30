#!/usr/bin/env bash
# Phase 4 bootstrap: the only things installed imperatively.
# kind cluster -> Traefik (ingress) -> Argo CD -> root Application.
# Everything after that is GitOps: commit to Git, Argo CD applies it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLUSTER=migration-lab

TRAEFIK_CHART_VERSION=43.0.0
ARGOCD_CHART_VERSION=10.20.2

if ! kind get clusters | grep -qx "$CLUSTER"; then
  kind create cluster --config "$ROOT/k8s/kind-config.yaml"
fi
kubectl config use-context "kind-$CLUSTER"

echo "==> Traefik"
helm upgrade --install traefik traefik --repo https://traefik.github.io/charts \
  --version "$TRAEFIK_CHART_VERSION" -n traefik --create-namespace \
  -f "$ROOT/k8s/bootstrap/traefik-values.yaml" --wait

echo "==> Argo CD"
helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm \
  --version "$ARGOCD_CHART_VERSION" -n argocd --create-namespace \
  -f "$ROOT/k8s/bootstrap/argocd-values.yaml" --wait

if grep -rq YOUR_GH_USER "$ROOT/argocd"; then
  echo
  echo "!! argocd/ still points at YOUR_GH_USER. Run: scripts/set-repo.sh <github-user>"
  echo "!! then push to GitHub and run: kubectl apply -f argocd/root.yaml"
  exit 0
fi

echo "==> Root Application (app-of-apps)"
kubectl apply -f "$ROOT/argocd/root.yaml"

echo
echo "Argo CD UI:  http://argocd.localtest.me:8080"
echo "User: admin  Password: $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
echo "App:         http://urlshort.localtest.me:8080  (once Argo CD has synced)"
