#!/usr/bin/env bash
# Writes infrastructure/ddns/sealedsecret.yaml (the ddns-updater config, which embeds the AWS keys).
#  - Plaintext lives ONLY in .secrets/ddns-route53.env (git-ignored), with three lines:
#      ZONE_ID=...  AWS_ACCESS_KEY_ID=...  AWS_SECRET_ACCESS_KEY=...
#  - Only the sealed (encrypted) secret is committed.
# Needs: kubectl (pointed at the cluster), kubeseal, python3, and the Sealed Secrets controller running.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
CREDS="$ROOT/.secrets/ddns-route53.env"
DOMAIN="cederqvist.fi"

[ -f "$CREDS" ] || { echo "Missing $CREDS (see header of this script)" >&2; exit 1; }
set -a
# shellcheck disable=SC1090
. "$CREDS"
set +a
: "${ZONE_ID:?}" "${AWS_ACCESS_KEY_ID:?}" "${AWS_SECRET_ACCESS_KEY:?}"

CONFIG="$(DOMAIN="$DOMAIN" python3 -c '
import json, os
e = os.environ
print(json.dumps({"settings": [{
    "provider": "route53", "domain": e["DOMAIN"], "ip_version": "ipv4",
    "zone_id": e["ZONE_ID"], "access_key": e["AWS_ACCESS_KEY_ID"],
    "secret_key": e["AWS_SECRET_ACCESS_KEY"], "ttl": 300}]}))')"

kubectl create secret generic ddns-updater-config -n ddns \
  --from-literal=config="$CONFIG" --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml \
  > "$HERE/sealedsecret.yaml"

echo "Wrote $HERE/sealedsecret.yaml"
