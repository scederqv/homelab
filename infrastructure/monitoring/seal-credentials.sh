#!/usr/bin/env bash
# Generates the Grafana admin password and the Telegraf MQTT secret, sealed for the monitoring namespace.
#  - Plaintext lives ONLY in .secrets/ (git-ignored). Only sealed ciphertext is committed.
#  - Telegraf reuses the `collector` password from .secrets/mosquitto-credentials.env
#    (run infrastructure/mosquitto/seal-credentials.sh first).
# Re-running reuses existing passwords; delete .secrets/grafana-credentials.env to rotate.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$ROOT/kubeconfig}"
GRAFANA_CREDS="$ROOT/.secrets/grafana-credentials.env"
MQTT_CREDS="$ROOT/.secrets/mosquitto-credentials.env"

[ -f "$MQTT_CREDS" ] || { echo "Missing $MQTT_CREDS; run infrastructure/mosquitto/seal-credentials.sh first" >&2; exit 1; }

mkdir -p "$ROOT/.secrets" && chmod 700 "$ROOT/.secrets"
if [ ! -f "$GRAFANA_CREDS" ]; then
  ( umask 077
    echo "GRAFANA_ADMIN_USER=admin" > "$GRAFANA_CREDS"
    echo "GRAFANA_ADMIN_PASSWORD=$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | cut -c1-24)" >> "$GRAFANA_CREDS" )
  echo "Generated new credentials in $GRAFANA_CREDS"
fi
# shellcheck disable=SC1090
. "$GRAFANA_CREDS"; . "$MQTT_CREDS"

seal() { kubeseal --controller-name sealed-secrets-controller --controller-namespace kube-system --format yaml; }

kubectl create secret generic grafana-admin -n monitoring \
  --from-literal=admin-user="$GRAFANA_ADMIN_USER" \
  --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
  --dry-run=client -o yaml | seal > "$HERE/sealedsecret-grafana-admin.yaml"

kubectl create secret generic telegraf-mqtt -n monitoring \
  --from-literal=MQTT_PASSWORD="$MQTT_COLLECTOR_PASSWORD" \
  --dry-run=client -o yaml | seal > "$HERE/sealedsecret-telegraf-mqtt.yaml"

echo "Wrote sealed secrets in $HERE"
