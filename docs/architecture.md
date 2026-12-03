# Architecture

## Goals

- Everything declarative: Ansible for the nodes, Argo CD for the cluster.
- Nothing is exposed to the internet. No port forwards. Private access via UniFi Teleport/WireGuard.
- Sensor data (ESP32, Ruuvi) flows in over MQTT from an isolated IoT network.

## Network

| Network | Subnet | Purpose |
|---|---|---|
| LAN | 192.168.0.0/24 | personal devices |
| Servers (planned) | 10.0.0.0/24 | k3s nodes |
| IoT (planned) | TBD | ESP32, Ruuvi gateway, smart devices |

Firewall intent (UniFi, default-deny between networks):

- LAN and VPN clients can reach Servers.
- Servers cannot initiate to LAN or IoT.
- IoT can reach only the MQTT broker (TLS port) plus DNS/NTP. No internet, no LAN.

## Data flow

```
ESP32 --MQTT--> Mosquitto --> Telegraf --> VictoriaMetrics --> Grafana
Ruuvi --BLE--> gateway (ESP32 / Ruuvi Gateway / Pi) --MQTT--> Mosquitto
Home Assistant <--> Mosquitto
```

## Cluster

- k3s; one server = single node, 2+ servers = HA with embedded etcd. See `ansible/`.
- `servicelb` is disabled; MetalLB (L2) provides LoadBalancer IPs from 192.168.0.240-250.
  Traefik takes the first, Mosquitto is pinned to .241 and Grafana to .242.
- Namespaces: `argocd`, `monitoring`, `iot`, `home-automation`, each default-deny ingress
  (`infrastructure/namespaces/`). Cross-namespace traffic needs an explicit NetworkPolicy.
- Ingress: the bundled Traefik, reachable only from LAN/VPN. There is no public ingress class.
- NetworkPolicies are not a hard isolation boundary (shared node kernels). If anything public is ever
  self-hosted, pin it to a dedicated node.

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
