# Architecture

## Goals

- Everything declarative: Ansible for the nodes, Argo CD for the cluster.
- Nothing is exposed to the internet by default. Public exposure is an explicit exception (see Exposure). Private access via UniFi Teleport/WireGuard.
- Sensor data (ESP32, Ruuvi) flows in over MQTT from an isolated IoT network.

## Network

| Network | Subnet | Purpose |
|---|---|---|
| LAN | 192.168.0.0/24 | personal devices |
| Servers | 10.0.0.0/24 | k3s nodes (network and firewall zone created, nodes not moved yet) |
| IoT (planned) | TBD | ESP32, Ruuvi gateway, smart devices |

Firewall intent (UniFi, default-deny between networks):

- LAN and VPN clients can reach Servers.
- Servers cannot initiate to LAN or IoT.
- IoT can reach only the MQTT broker (TLS port) plus DNS/NTP. No internet, no LAN.

## UniFi configuration (as built, Cloud Gateway Ultra)

- **Servers network:** `10.0.0.0/24`, gateway `10.0.0.1`, VLAN 10, in its own **Servers** firewall zone.
  DHCP range `10.0.0.100-199`. Static/reserved: nodes `10.0.0.11-13`; MetalLB pool `10.0.0.240-250`.
- Each ProDesk plugs into its own Cloud Gateway Ultra LAN port, with that port's native network set to Servers.
- **Zone policies:**
  - Internal (Default network only) -> Servers: allow. The isolated `192.168.1.0/24` network stays blocked.
  - VPN (Teleport/WireGuard) -> Servers: allow.
  - Servers -> Internal/VPN/Hotspot/DMZ: blocked (return traffic allowed). Servers -> External and Gateway: allowed.
  - External -> Servers: return traffic only, plus one forward of 443 to the public Traefik IP once configured (see Exposure).
- Planned: an **IoT** zone/network. IoT -> Servers allow only TCP 1883/8883 to the MQTT broker; IoT -> everything else blocked.
- Exposing a service publicly later is an explicit exception (port-forward to one MetalLB IP, see `docs/roadmap.md`),
  not a property of the zone.

## Data flow

```
ESP32 --MQTT--> Mosquitto --> Telegraf --> VictoriaMetrics --> Grafana
Ruuvi --BLE--> gateway (ESP32 / Ruuvi Gateway / Pi) --MQTT--> Mosquitto
Home Assistant <--> Mosquitto
```

## Cluster

- k3s; one server = single node, 2+ servers = HA with embedded etcd. See `ansible/`.
- `servicelb` is disabled; MetalLB (L2) provides LoadBalancer IPs from 10.0.0.240-250 (the Servers VLAN; L2 announcements only work on the nodes' own network).
  Traefik takes the first, Mosquitto is pinned to .241, Grafana to .242, Home Assistant to .243 and the public Traefik to .244.
  Grafana (port 80) and Home Assistant (port 80) are also served over HTTPS under their own hostnames (see Exposure); the plain
  IPs stay for now.
- Namespaces: `argocd`, `monitoring`, `iot`, `home-automation`, `ddns`, `cert-manager`, `traefik-public`, `web`, `minecraft`, `portal`, `immich`, `album`, each default-deny ingress
  (`infrastructure/namespaces/`). Cross-namespace traffic needs an explicit NetworkPolicy.
- Ingress: two Traefik instances, see Exposure.

## Exposure

Public and private workloads run on the same, uniform nodes. What differs is the ingress path and the namespace:

- **Internal:** the bundled Traefik (class `traefik`, the default class, `10.0.0.240`). Never forwarded, so only
  LAN and VPN reach it. Namespaces are labelled `homelab/exposure: internal`. The web UIs (Argo CD, Grafana, Home
  Assistant) are served at `<app>.<domain>` by Ingresses in `infrastructure/internal-ingress`, one wildcard certificate
  (default TLS store of this Traefik, issued by `letsencrypt-prod`), and plain A records in Route 53 pointing at
  `10.0.0.240` (create them by hand; nothing manages them). `homelab.<domain>` is a small landing page (`infrastructure/portal`,
  nginx, `portal` namespace) linking to the others. `HelmChartConfig` restricts this Traefik to its own class
  and redirects HTTP to HTTPS. Home Assistant needs `http: trusted_proxies` in its config; an init container adds it.
- **Immich** (`clusters/home/apps/immich.yaml` plus `infrastructure/immich`, internal only) serves the photo library at
  `photos.<domain>` on the internal Traefik. Only the exported JPEG albums live here (RAW archive stays on the workstation and in
  Backblaze). Nothing is pinned to a node: memory requests are set honestly and the scheduler places the pods (the `local-path` library
  and Postgres volumes then tie their pods to the node they first landed on). The chart bundles no
  database, so Postgres (VectorChord image from the release's compose file) is our own Deployment. The DB password is sealed
  (`infrastructure/immich/seal-credentials.sh`). Immich cannot run under a path prefix, so any `/album` on the homepage can only be a redirect.
- **Public album links** (`infrastructure/album`, namespace `album`, `https://album.<domain>`): immich-public-proxy (pinned by tag and
  digest) serves only the links shared in Immich. It needs no API key, is stateless and read-only, runs non-root, and downloads are off and
  EXIF/GPS hidden by default. The Immich login, API and library stay internal at `photos.<domain>`; the only path from the public side is
  `album` -> `immich-server:2283`, opened by one NetworkPolicy on each side (the `album` namespace is default-deny in both directions).
  Needs a Route 53 CNAME `album` -> apex (an explicit record, so the internal wildcard does not catch it) and the cert-manager IAM policy to
  allow `_acme-challenge.album.<domain>`. Share links use random keys and are not enumerable; family albums get a password in Immich and are
  never linked from the homepage. The proxy's own `robots.txt` disallows everything.
- **Public:** a second Traefik (`infrastructure/traefik-public`, class `public`, `10.0.0.244`). The router forwards
  WAN 443 to that one IP and nothing else. A workload is public only if its Ingress sets `ingressClassName: public`.
  Public namespaces are labelled `homelab/exposure: public`, are default-deny in both directions and allow only
  the public Traefik in. Pods run non-root with a read-only filesystem and no service account token.
- **Minecraft** (`infrastructure/minecraft`, GT New Horizons, `10.0.0.245:25565`, players connect to
  `minecraft.<domain>`, a CNAME to the apex that DDNS keeps current) is public too, but raw TCP, so it
  bypasses Traefik: a MetalLB IP with `externalTrafficPolicy: Local` and a UniFi forward of WAN 25565. Mods make it
  high-risk, so its namespace allows only the game port in and only the public internet out (no private ranges, no
  API server). Whitelist and ops names live in a sealed secret (`seal-players.sh`). The world sits on a `local-path`
  volume (the pod is tied to its node) with a daily on-node backup (7 days). A read-only rclone HTTP server beside that
  volume (`backup-source`) and a CronJob on trogdor3 (`backup-pull`, every 6 h) copy new backups to a volume on trogdor3
  (30 days, never deletes on an empty source). Pull, not push, so the game pod has no access to the copy; a
  NetworkPolicy opens just that path. Same house and power: not a disaster-recovery copy.
- TLS comes from cert-manager (DNS-01 via Route 53, `letsencrypt-staging` and `letsencrypt-prod` ClusterIssuers);
  the DDNS updater keeps the apex A record on the current WAN IP.
- Nodes stay identical so draining and kured reboots keep working; single replicas just reschedule.
  NetworkPolicies are not a hard isolation boundary (shared node kernels), which is accepted for static content.

## Updates and reboots

- **Packages:** `unattended-upgrades` runs nightly on every node (list refresh about 00:15, upgrade about 01:00,
  each with a random per-node delay). `prepare.yml` configures it, including `Automatic-Reboot "false"`.
- **Reboots:** [kured](https://kured.dev) (`clusters/home/apps/kured.yaml`) reboots nodes only inside a
  02:00-05:00 window (Europe/Helsinki). It takes a cluster-wide lock, so **one node at a time**: cordon,
  drain, reboot, uncordon, then the next node. Nodes therefore never need separate schedules.
- **Signal:** Debian does not write `/var/run/reboot-required`, so a `homelab-reboot-required` systemd timer
  (installed by `prepare.yml`, every 10 minutes) creates it when a newer kernel than the running one is installed.
- **Limits:** with a single server, rebooting it takes the API down for a couple of minutes; workloads on other
  nodes keep running. `local-path` volumes (Mosquitto, VictoriaMetrics, Grafana) are tied to their node, so those
  pods stay down until that node is back. Re-running `prepare.yml` on a live node reboots it **without** draining
  if a newer kernel is pending; prefer letting kured do it.

## GitOps

```
bootstrap/install.sh        helm install Argo CD (pinned) + apply root.yaml     [once]
clusters/home/root.yaml     root Application -> clusters/home/apps/
clusters/home/apps/*.yaml   one Application per component (sync waves order them)
infrastructure/             manifests/values those Applications point at
```

Argo CD manages itself (`clusters/home/apps/argocd.yaml`), sharing
`infrastructure/argocd/values.yaml` with the bootstrap. Chart versions are pinned in two places
(`bootstrap/install.sh` and the Application); bump both together.

Sync waves: Argo CD (-10), Sealed Secrets and namespaces (-5), everything else (0).

## Secrets

Sealed Secrets. Only ciphertext is committed. Back up the controller key outside the repo.

Back up (the controller runs in `kube-system`; the file is gitignored, copy it to offline storage too):

```
KUBECONFIG=./kubeconfig kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > .secrets/sealed-secrets-key.yaml
chmod 600 .secrets/sealed-secrets-key.yaml
```

Restore after a cluster rebuild, before the controller has created a new key (apply the key while Argo CD
is syncing Sealed Secrets, or right after installing it), then restart the controller so it picks the key up:

```
kubectl apply -f .secrets/sealed-secrets-key.yaml
kubectl -n kube-system rollout restart deployment sealed-secrets-controller
```

If the controller already generated a new key, both keys can coexist: the controller decrypts with any key
it holds and seals with the newest. Without the backup, every SealedSecret in the repo must be re-sealed
(for example `infrastructure/mosquitto/seal-credentials.sh`).
