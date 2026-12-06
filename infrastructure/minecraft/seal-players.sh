#!/usr/bin/env bash
# Writes infrastructure/minecraft/sealedsecret.yaml (op and whitelist player names).
#  - Plaintext lives ONLY in .secrets/minecraft.env (git-ignored), with two lines of comma-separated names:
#      OPS=name1  WHITELIST=name1,name2
#  - Only the sealed (encrypted) secret is committed. Re-run after editing the file, then commit and push.
# Needs: kubectl (pointed at the cluster), kubeseal, and the Sealed Secrets controller running.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
CREDS="$ROOT/.secrets/minecraft.env"

[ -f "$CREDS" ] || { echo "Missing $CREDS (see header of this script)" >&2; exit 1; }
# shellcheck disable=SC1090
. "$CREDS"
: "${OPS:?}" "${WHITELIST:?}"

kubectl create secret generic minecraft-players -n minecraft \
  --from-literal=ops="$OPS" --from-literal=whitelist="$WHITELIST" --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml \
  > "$HERE/sealedsecret.yaml"

echo "Wrote $HERE/sealedsecret.yaml"
