#!/usr/bin/env bash
# One-time bootstrap: install Argo CD from the pinned chart, then hand control
# to the root Application. After this Argo CD upgrades itself from git.
set -euo pipefail

ARGOCD_CHART_VERSION="10.20.2"   # keep in sync with clusters/home/apps/argocd.yaml
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"

helm repo add argo https://argoproj.github.io/argo-helm >/dev/null
helm repo update argo >/dev/null

helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  --version "$ARGOCD_CHART_VERSION" \
  -f "$ROOT/infrastructure/argocd/values.yaml" \
  --wait

kubectl apply -f "$ROOT/clusters/home/root.yaml"

echo
echo "Argo CD installed. Initial admin password:"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
echo "Port-forward the UI:  kubectl -n argocd port-forward svc/argocd-server 8080:80"
