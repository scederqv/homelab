# Architecture

## Goals

- Everything declarative: Ansible for the nodes, Argo CD for the cluster.
- Nothing is exposed to the internet. No port forwards. Private access via UniFi Teleport/WireGuard.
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
  - External -> Servers: return traffic only. Nothing is port-forwarded.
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
  Traefik takes the first, Mosquitto is pinned to .241, Grafana to .242 and Home Assistant to .243.
  Grafana (port 80) and Home Assistant (port 80) are the web UIs exposed to the LAN; there is no TLS or hostname yet.
- Namespaces: `argocd`, `monitoring`, `iot`, `home-automation`, each default-deny ingress
  (`infrastructure/namespaces/`). Cross-namespace traffic needs an explicit NetworkPolicy.
- Ingress: the bundled Traefik, reachable only from LAN/VPN. There is no public ingress class.
- NetworkPolicies are not a hard isolation boundary (shared node kernels). If anything public is ever
  self-hosted, pin it to a dedicated node.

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
