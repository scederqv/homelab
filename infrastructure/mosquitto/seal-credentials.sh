#!/usr/bin/env bash
# Generates MQTT credentials and writes infrastructure/mosquitto/sealedsecret.yaml.
#  - Plaintext passwords live ONLY in .secrets/mosquitto-credentials.env (git-ignored).
#  - Only the sealed (encrypted) secret is committed.
# Re-running reuses existing passwords; delete the .env file to rotate them.
# Needs: kubectl (pointed at the cluster), kubeseal, and the Sealed Secrets controller running.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
CREDS="$ROOT/.secrets/mosquitto-credentials.env"
USERS="esp32 collector homeassistant"
IMAGE="eclipse-mosquitto:2.1.4-alpine"   # keep in sync with deployment.yaml

mkdir -p "$ROOT/.secrets" && chmod 700 "$ROOT/.secrets"
if [ ! -f "$CREDS" ]; then
  ( umask 077
    for u in $USERS; do
      echo "MQTT_$(echo "$u" | tr a-z A-Z)_PASSWORD=$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | cut -c1-24)"
    done > "$CREDS" )
  echo "Generated new credentials in $CREDS"
fi
# shellcheck disable=SC1090
. "$CREDS"

# Hash with mosquitto_passwd in a throwaway pod (no local mosquitto install needed).
CMD="rm -f /tmp/p; touch /tmp/p"
for u in $USERS; do
  var="MQTT_$(echo "$u" | tr a-z A-Z)_PASSWORD"
  CMD="$CMD; mosquitto_passwd -b /tmp/p $u '${!var}'"
done
CMD="$CMD; cat /tmp/p"

PASSWD="$(kubectl run mosq-passwd -n iot --rm -i -q --restart=Never --image="$IMAGE" \
  --command -- sh -c "$CMD" | grep -E '^[a-z0-9]+:\$')"

kubectl create secret generic mosquitto-passwd -n iot \
  --from-literal=passwd="$PASSWD" --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml \
  > "$HERE/sealedsecret.yaml"

echo "Wrote $HERE/sealedsecret.yaml ($(grep -c ':' <<<"$PASSWD") users)"
