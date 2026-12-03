# Roadmap and decisions

Working notes so the project can be picked up from any machine. Last updated 2026-12-03 (night).

## Status

- **trogdor1** (ProDesk 400 G6 Mini, 192.168.0.41) is up: Debian 13, single-node k3s (SQLite), Ready.
  Reachable as `scederqv@192.168.0.41`. The second ProDesk and the optional third have not arrived yet.
- Verified on real hardware (2026-12-03): `prepare.yml` (idempotent, survives a reboot), `k3s.yml`,
  `bootstrap/install.sh`. Argo CD self-manages; Sealed Secrets and the namespaces/default-deny
  policies are synced and healthy.
- **MetalLB** (L2, pool 192.168.0.240-250) and **Mosquitto** (`iot` namespace, 192.168.0.241:1883) are
  deployed and tested end to end from the LAN: anonymous/wrong-password refused, topic ACLs enforced.
  Traefik got 192.168.0.240 from the pool.
- **VictoriaMetrics, Grafana and a Telegraf MQTT bridge** are deployed (`monitoring` namespace) and tested
  end to end: publishing `sensors/<device>/<measurement>` (plain number) to Mosquitto shows up as
  `<measurement>{device="<device>"}` in VictoriaMetrics and is queryable from Grafana at http://192.168.0.242
  (admin password in `.secrets/grafana-credentials.env`). Kubernetes metrics are scraped too.
  Note: the `grafana/grafana` Helm chart is deprecated; we use `grafana-community/grafana`.
- The node arrived with a full GNOME desktop installed. It was stripped by hand (1503 -> 351 packages,
  4.9 GB -> 1.2 GB used): GNOME, LibreOffice, Firefox, CUPS, Avahi, Bluetooth, ModemManager,
  wpasupplicant, GTK/Mesa/SANE libs, GPU/sound firmware, `locales-all`, the old kernel.
  Kept on purpose: NetworkManager (manages the NIC) and `libbluetooth3` (NetworkManager links it).
  For future nodes, choose only "SSH server" + "standard system utilities" in the Debian installer
  and none of this is needed.
- Not in git, exists only on the machine that ran Ansible: `ansible/inventory/hosts.yml`,
  `.secrets/k3s_token`, `.secrets/mosquitto-credentials.env` and `.secrets/grafana-credentials.env`
  (plaintext passwords), `kubeconfig`. See "Working on another machine" below.

## Decisions

- k3s; 1 server = SQLite, 2+ servers = HA with embedded etcd. `servicelb` disabled (MetalLB later).
- Topology depends on whether the third ProDesk is won. If the Pi is a dedicated control plane, set
  `k3s_server_taint: true` and run it from a USB SSD. Otherwise a ProDesk is the (schedulable) server.
- OS: Debian stable (13), minimal install with SSH server only. Leave the root password empty in the installer so your user gets sudo.
- GitOps: Argo CD self-managed; app-of-apps; one monorepo. App source code gets its own repos if/when it exists.
- Secrets: Sealed Secrets; repo is public, so never commit plaintext. gitleaks via pre-commit.
- Metrics: VictoriaMetrics + Grafana (over Prometheus, for long sensor retention).
- Remote access: UniFi Teleport/WireGuard. No port forwards, nothing public for now. Tailscale is optional later.
- Namespaces per system (`argocd`, `monitoring`, `iot`, `home-automation`; `metallb-system`,
  `cert-manager` when added), created alongside the app that uses them. Exposure is enforced by
  ingress class and firewall, not namespace names.
- Blog: deferred. Static hosting (GitHub/Cloudflare Pages) is preferred over self-hosting.

## Network plan

| Network | Subnet | State |
|---|---|---|
| LAN | 192.168.0.0/24 | in use |
| DMZ | 192.168.3.0/24 | exists, unused |
| Daughter's network | 192.168.1.0/24 | exists, unused |
| Servers (k3s) | 10.0.0.0/24 | planned |
| IoT | TBD | planned |

Firewall intent: LAN/VPN -> Servers; Servers cannot initiate to LAN/IoT; IoT may reach only the MQTT
broker (TLS) plus DNS/NTP, no internet. Gateway is a UniFi Cloud Gateway Ultra, 1 Gbit Telia.

## Next steps

1. Back up the Sealed Secrets controller key outside the repo (do this before sealing anything else).
   Note: `mosquitto-passwd` is already sealed with the current key; losing it means re-running
   `infrastructure/mosquitto/seal-credentials.sh`.
2. Change the Argo CD admin password (or disable the admin user) and delete `argocd-initial-admin-secret`.
3. **Migration to the Servers network and 3-node HA** (in this order):
   - Done in UniFi: Servers network + zone, firewall policies. Still to do there: set the three gateway
     ports' native network to Servers, DHCP reservations (`10.0.0.11-13`, by MAC) once nodes are known.
   - Move `trogdor1` (carry it downstairs, plug into a Servers port). Update `ansible/inventory/hosts.yml` to the
     new IP, re-run `k3s.yml`, change the MetalLB pool and the Mosquitto/Grafana IPs in Git to `10.0.0.240-250`
     (`.241` Mosquitto, `.242` Grafana), verify.
   - Install Debian (minimal, DHCP, hostname set) on `trogdor2`, later `trogdor3` (i5-10400T, arriving ~2026-12-10).
     Add them as `k3s_server` hosts, run `prepare.yml` and `k3s.yml`: this converts `trogdor1` from SQLite to
     embedded etcd (`--cluster-init`, one-way) and joins the others.
   - Caveat: `local-path` volumes (Mosquitto, VictoriaMetrics, Grafana) stay tied to `trogdor1`. HA covers the
     control plane only. Rely on backups, or add replicated storage (Longhorn) later.
4. MQTT is plain (port 1883) with auth. Add TLS (8883) once cert-manager + a domain are in place,
   and restrict who can reach it in the UniFi firewall (IoT VLAN -> broker only).
5. Home Assistant (`home-automation`, `homeassistant` MQTT user), a first sensor dashboard in Grafana once
   real data flows, and a permanent address for Argo CD/Grafana (Traefik ingress + a Route53 record;
   cert-manager for HTTPS). Until then: Grafana is at 192.168.0.242, Argo CD via `kubectl port-forward`.
6. When more nodes arrive: add them to the inventory. Agents join with `k3s.yml`; for HA (3 servers) the
   first server must be converted to embedded etcd (`--cluster-init`), which is a one-way step, so decide first.
7. Label namespaces with their exposure tier (e.g. `homelab/exposure: internal`).
8. Decide on BLE gateway for Ruuvi tags (ESP32 proxy, Ruuvi Gateway, or the Pi).
9. Tighten `write-kubeconfig-mode` (currently 0644 on the node) and consider a firewall on the node.

## Later: public exposure

Only if wanted. Needs, in order:

1. Confirm no CGNAT: compare the gateway's WAN IP with what an external IP checker shows from a device
   on the home LAN. If they differ, port forwarding is impossible and a tunnel is needed instead.
2. DDNS updater (CronJob or `ddns-updater`) keeping the Route53 A record for the domain current.
   IPv4 only (no IPv6 on the line). Least-privilege IAM limited to the one hosted zone, stored as a Sealed Secret.
3. A separate `public` ingress class and MetalLB IP, with a router forward of 443 to it.
4. Public workloads on a dedicated node in the DMZ VLAN (taints + `nodeSelector`), restrictive
   NetworkPolicies. Namespaces and NetworkPolicies are not a hard boundary on a shared node.
5. cert-manager with DNS-01 via Route53 (separate IAM user, TXT records only) for browser-trusted
   certs on internal services as well.

## Working on another machine

- Git identity is repo-local, not global. Set it again after cloning:
  `git config user.name ...` and `git config user.email ...` (use the personal address, not a work one).
- `pre-commit install` after cloning; needs `pre-commit` and `gitleaks`.
- Not in git, recreate or copy as needed: `ansible/inventory/hosts.yml`, `.secrets/k3s_token`
  (regenerated by the playbook if missing, but a new token means re-joining nodes), `kubeconfig`.
