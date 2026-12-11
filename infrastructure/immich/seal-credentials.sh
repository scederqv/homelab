#!/usr/bin/env bash
# Generates the Immich database password and seals it for the immich namespace.
#  - Plaintext lives ONLY in .secrets/ (git-ignored). Only sealed ciphertext is committed.
#  - Postgres and Immich both read the same secret (key `password`).
# Re-running reuses the existing password; delete .secrets/immich-credentials.env to rotate
# (rotating also needs ALTER USER in the running database).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
CREDS="$ROOT/.secrets/immich-credentials.env"

mkdir -p "$ROOT/.secrets" && chmod 700 "$ROOT/.secrets"
if [ ! -f "$CREDS" ]; then
  ( umask 077
    echo "IMMICH_DB_PASSWORD=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | cut -c1-32)" > "$CREDS" )
  echo "Generated new credentials in $CREDS"
fi
# shellcheck disable=SC1090
. "$CREDS"

kubectl create secret generic immich-postgres -n immich \
  --from-literal=password="$IMMICH_DB_PASSWORD" \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml \
  > "$HERE/sealedsecret.yaml"

echo "Wrote $HERE/sealedsecret.yaml"
