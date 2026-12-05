#!/usr/bin/env bash
# Writes infrastructure/cert-manager/sealedsecret.yaml (AWS keys for the DNS-01 solver).
#  - Plaintext lives ONLY in .secrets/cert-manager-route53.env (git-ignored), with two lines:
#      AWS_ACCESS_KEY_ID=...  AWS_SECRET_ACCESS_KEY=...
#  - Only the sealed (encrypted) secret is committed.
# Needs: kubectl (pointed at the cluster), kubeseal, and the Sealed Secrets controller running.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
CREDS="$ROOT/.secrets/cert-manager-route53.env"

[ -f "$CREDS" ] || { echo "Missing $CREDS (see header of this script)" >&2; exit 1; }
# shellcheck disable=SC1090
. "$CREDS"
: "${AWS_ACCESS_KEY_ID:?}" "${AWS_SECRET_ACCESS_KEY:?}"

kubectl create secret generic route53-credentials -n cert-manager \
  --from-literal=access-key-id="$AWS_ACCESS_KEY_ID" \
  --from-literal=secret-access-key="$AWS_SECRET_ACCESS_KEY" --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml \
  > "$HERE/sealedsecret.yaml"

echo "Wrote $HERE/sealedsecret.yaml"
