# Roadmap and decisions

Working notes so the project can be picked up from any machine. Last updated 2026-12-03 (night).

## Status

- **trogdor1** (ProDesk 400 G6 Mini, `10.0.0.41`, Servers VLAN) is the k3s server (SQLite), Ready.
  **trogdor2** (`10.0.0.42`, Servers VLAN) joined as an **agent** on 2026-12-03 and is Ready. Both are
  reachable as `scederqv@<ip>` and prepared with `prepare.yml`. **trogdor3** (`10.0.0.43`, Servers VLAN) joined as an **agent** on 2026-12-07 and is Ready. `k3s_version` is now pinned to `v1.37.2+k3s1` in `group_vars/all.yml` (unpinned, a new node got a newer patch than the servers).
  Decision 2026-12-07: stay at **one server (SQLite) and two agents**. The etcd conversion was dropped:
  each extra server costs about 1.5 GB RAM (k3s-server ~1.7 GB RSS vs k3s-agent ~0.24 GB, measured), and
  HA would not help the apps anyway while their `local-path` volumes are tied to trogdor1.
- Verified on real hardware (2026-12-03): `prepare.yml` (idempotent, survives a reboot), `k3s.yml`,
  `bootstrap/install.sh`. Argo CD self-manages; Sealed Secrets and the namespaces/default-deny
  policies are synced and healthy.
- **MetalLB** (L2, pool `10.0.0.240-250`) and **Mosquitto** (`iot` namespace, `10.0.0.241:1883`) were
  tested end to end from the LAN while the node was still on 192.168.0.x (anonymous/wrong-password
  refused, topic ACLs enforced). The pool, Mosquitto and Grafana addresses were then moved to the Servers
  VLAN and verified from the LAN on 2026-12-03 (Grafana, Mosquitto port, Traefik). Traefik takes the first address (`10.0.0.240`).
- **VictoriaMetrics, Grafana and a Telegraf MQTT bridge** are deployed (`monitoring` namespace) and tested
  end to end: publishing `sensors/<device>/<measurement>` (plain number) to Mosquitto shows up as
  `<measurement>{device="<device>"}` in VictoriaMetrics and is queryable from Grafana at http://10.0.0.242
  (admin password in `.secrets/grafana-credentials.env`). Kubernetes metrics are scraped too.
  Note: the `grafana/grafana` Helm chart is deprecated; we use `grafana-community/grafana`.
- **kured, node-exporter, kube-state-metrics and Home Assistant** are deployed (2026-12-03). VictoriaMetrics scrapes
  both exporters (all targets up); Grafana has two dashboards as code: `k3s overview`
  (`infrastructure/monitoring/dashboards/k3s-overview.json`, loaded through a labelled ConfigMap) and
  Node Exporter Full (grafana.com 1860, revision 46, downloaded at pod start). Grafana login is `admin` with the
  password in `.secrets/grafana-credentials.env`; on a new machine, read it back with
  `kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d`.
  Not yet exercised: a real kured reboot (create `/var/run/reboot-required` on a node during the 02:00-05:00 window to test).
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
- Remote access: UniFi Teleport/WireGuard. The only planned port forward is 443 to the public Traefik (see "Later: public
  exposure"). Tailscale is optional later.
- Namespaces per system (`argocd`, `monitoring`, `iot`, `home-automation`; `metallb-system`,
  `cert-manager` when added), created alongside the app that uses them. Exposure is enforced by
  ingress class and firewall, not namespace names.
- Updates: nightly `unattended-upgrades` (configured by `prepare.yml`); reboots by kured, one node at a time
  in a 02:00-05:00 window after draining. Chosen over apt's own `Automatic-Reboot` (no drain, nodes could reboot
  together) and over per-node cron schedules (the cluster lock does the serialising). See `docs/architecture.md`.
- Homepage: decided 2026-12-05 to self-host at the apex of my own domain with nothing in front (no CDN or
  proxy). The apex A record (set by hand, unchanged since June 2026) will be kept current by a DDNS updater. It is
  served by a static-site pod behind a second, public Traefik (see "Later: public exposure"). All nodes stay
  identical on the Servers VLAN; there is no dedicated or DMZ node, and single replicas are fine. Accepted trade-offs: the home
  IP is public (it already is in DNS), no DDoS protection, uptime follows the home line.

## Network plan

| Network | Subnet | State |
|---|---|---|
| LAN | 192.168.0.0/24 | in use |
| DMZ | 192.168.3.0/24 | exists, unused |
| Daughter's network | 192.168.1.0/24 | exists, unused |
| Servers (k3s) | 10.0.0.0/24 | in use (trogdor1 .41, trogdor2 .42, MetalLB .240-250) |
| IoT | TBD | planned |

Firewall intent: LAN/VPN -> Servers; Servers cannot initiate to LAN/IoT; IoT may reach only the MQTT
broker (TLS) plus DNS/NTP, no internet. Gateway is a UniFi Cloud Gateway Ultra, 1 Gbit Telia.

## Next steps

1. Done 2026-12-04: Sealed Secrets controller key exported to `.secrets/sealed-secrets-key.yaml` (see
   `docs/architecture.md`, Secrets) and a copy stored in the password manager (1Password). Several secrets are
   sealed with this key (Mosquitto, Grafana); losing it means re-sealing them.
2. Done 2026-12-06: Argo CD admin password changed and `argocd-initial-admin-secret` deleted.
3. **Migration to the Servers network and 3-node HA** (in this order):
   - Done: Servers network + zone and firewall policies in UniFi; trogdor1 and trogdor2 are on the Servers
     VLAN (trogdor1 on a gateway port, trogdor2 via a port on the Simon-Office U6-IW AP), inventory updated,
     MetalLB pool and the Mosquitto/Grafana IPs moved to `10.0.0.240-250` in Git (`.241`, `.242`).
     The nodes use `10.0.0.41`/`.42` rather than the originally planned `.11-13`; keep both reserved by MAC.
   - To verify after Argo CD syncs: the three LoadBalancer IPs answer from the LAN, Mosquitto auth still works,
     Grafana loads.
   - `trogdor3` (i5-10400T, installed and joined as an agent 2026-12-07). Dropped, see the decision above:
     moving trogdor2/trogdor3 to `k3s_server` (converts `trogdor1` to embedded etcd with `--cluster-init`,
     one-way; an agent must be uninstalled with `k3s-agent-uninstall.sh` before rejoining as a server).
     Revisit only together with replicated storage (Longhorn).
   - Caveat: `local-path` volumes (Mosquitto, VictoriaMetrics, Grafana) stay tied to `trogdor1`. Rely on
     backups, or add replicated storage (Longhorn) later.
4. MQTT is plain (port 1883) with auth. Add TLS (8883) once cert-manager + a domain are in place,
   and restrict who can reach it in the UniFi firewall (IoT VLAN -> broker only).
5. Home Assistant is deployed (`infrastructure/homeassistant`, `10.0.0.243`, image pinned to 2026.11.3) and answers with
   its onboarding redirect. **Create the owner account at once** (the first visitor can claim it), then add the MQTT integration
   (broker `mosquitto.iot.svc`, user `homeassistant`). It runs without host networking, so it cannot auto-discover
   LAN/IoT devices (mDNS/SSDP); MQTT works. Device discovery needs a decision on the IoT VLAN and firewall (Servers
   cannot initiate to IoT today). Also: a first sensor dashboard in Grafana once
   real data flows, and (written 2026-12-05, see `docs/architecture.md`, Exposure) permanent HTTPS addresses for Argo CD, Grafana and
   Home Assistant on the internal Traefik. Needs three Route 53 A records (`argocd`, `grafana`, `homeassistant`) pointing at
   `10.0.0.240`, created by hand. Until they exist: Grafana is at 10.0.0.242, Argo CD via `kubectl port-forward`.
   Once the hostnames work, consider turning the Grafana and Home Assistant LoadBalancers into ClusterIPs.
6. When more nodes arrive: add them to the inventory. Agents join with `k3s.yml`; for HA (3 servers) the
   first server must be converted to embedded etcd (`--cluster-init`), which is a one-way step, so decide first.
6a. GT New Horizons server (2.9.2, Java 25) written 2026-12-06, public, pinned to trogdor2 (most CPU-hungry app: trogdor1 is the control plane, trogdor3 is a slower i5; also keeps the local-path volume on one node): Application `minecraft`. Needs a UniFi forward of
   TCP 25565 to `10.0.0.245` and a Route 53 CNAME `minecraft` -> apex (both by hand; written 2026-12-09, with the `homelab` landing page in `infrastructure/portal` and its A record `homelab` -> `10.0.0.240`). Pack upgrades replace all configs and can break worlds: back up, then bump
   `GTNH_PACK_VERSION` by hand. Off-node backup copy to trogdor3 done 2026-12-07 (restore not yet tested; a copy outside the house is still open). Re-seal players with `infrastructure/minecraft/seal-players.sh`.
7. Done 2026-12-05: namespaces managed in `infrastructure/namespaces` carry `homelab/exposure: internal|public`.
7a. Immich (chart 0.13.4, v3.4.2) deployed 2026-12-11, internal only at `photos.<domain>` (wildcard Route 53 record `*` A ->
   `10.0.0.240` covers new internal hostnames; explicit records win). Server memory limit is 4Gi (2Gi was OOMKilled during face clustering).
   Public sharing works through immich-public-proxy (`infrastructure/album`, `https://album.<domain>`, verified end to end): it serves only
   links shared in Immich, `/` is a 404 on purpose, its own `robots.txt` disallows everything. It needed the cert-manager IAM policy to allow
   `_acme-challenge.album.<domain>` (`infrastructure/cert-manager/iam-policy.json`) and an explicit Route 53 CNAME `album` -> apex. Decision
   2026-12-11: no public `/album` link on the homepage. Links are created per person in Immich (custom slug, password for family albums)
   and sent privately, so nothing public points at the photos. Apex certificate is on `letsencrypt-prod` and the WAN 443 forward is in
   place (see "Later: public exposure"). Still open: backup (see 7b). Lightroom contract ends in 2-4
   months: export albums as full-quality JPEG folders before then (CLI/immich-go can recreate albums from folders).
7a2. Search archive (2026-12-11): to find things like cats across the whole camera library (about 60,000 photos on the workstation's
   `I:` drive, 1 TB, mostly Nikon NEF and Lightroom DNG), a workstation script (`~/photo-previews/make-previews.sh`, not in Git) writes
   1600 px search-only JPEG previews (about 8 GB; embedded JPEG of NEF/DNG, keywords/date/GPS/orientation copied; videos skipped).
   They go to the `immich-archive` volume (read-only at `/archive` in the server pod) and are added as an external library of a
   separate Immich user, so they stay out of the curated timeline. Indexing 60,000 photos on CPU takes many hours. Regenerable, so
   left out of the backup (thumbnails and ML data it creates are regenerable too). The DNG embedded previews are only 1024 px (weak for
   small faces). TEMPORARY while the archive indexes (set 2026-12-11 through the API): Immich face recognition, OCR and duplicate
   detection are OFF and smartSearch/thumbnail concurrency is raised to 4/6; turn them back on in Administration -> Settings -> Machine
   Learning afterwards (old values: smartSearch 2, thumbnailGeneration 3, all three features on). The archive user `archive@cederqvist.fi` and
   the external library exist; credentials are in `.secrets/immich-archive-user.env` and `.secrets/immich-api.env` (an admin API key
   named `claude-archive-setup`, revoke it under Account Settings -> API Keys when the work is done).
7b. Parked (decided 2026-12-11): disaster recovery, so that after a total loss the cluster can be redeployed with its data. The camera
   library on the workstation (RAW and everything, tens of thousands of photos, backed up to Backblaze) is the source of truth for
   editing, but it does not say which photos are hosted: the curated set (a few percent, 20-40 GB) and its albums exist as a unit only in
   Immich, so the Immich database AND library both need an offsite backup. Do it before investing much curation time in Immich.
   One mechanism (rclone to a Backblaze B2 bucket, crypt-encrypted, bucket-scoped key without delete, `rclone copy` never `sync`)
   can serve all of it: Immich Postgres dump and library, the Minecraft world (the "copy outside the house" in item 6a is still open)
   and the Home Assistant config. Rebuild
   inputs that are not in Git: the Sealed Secrets key (1Password, `.secrets/sealed-secrets-key.yaml`), the other `.secrets/*.env`
   files and `ansible/inventory/hosts.yml`. A restore has not been tested for anything yet.
8. Decide on BLE gateway for Ruuvi tags (ESP32 proxy, Ruuvi Gateway, or the Pi).
9. Tighten `write-kubeconfig-mode` (currently 0644 on the node) and consider a firewall on the node.

## Later: public exposure

Only if wanted. Needs, in order:

1. Done 2026-12-05: no CGNAT. The gateway's WAN IP equals what `curl -4 ifconfig.me` returns from trogdor1,
   so port forwarding is possible. (From the workstation the check can lie if NordVPN is silently connected.)
2. DDNS updater keeping the Route53 A record for the apex of my domain current. Deployed 2026-12-05
   (`infrastructure/ddns`, qdm12/ddns-updater, Application `ddns`); it reports the record up to date. Not yet
   proven: an actual write (the IAM policy is scoped to the apex A record, so loosen its `Condition` if the first
   real IP change gets `AccessDenied`). IPv4 only (no IPv6 on the line). To re-seal on a rebuild: IAM user with
   `infrastructure/ddns/iam-policy.json` (replace `ZONE_ID`), keys and zone ID in `.secrets/ddns-route53.env`,
   then run `infrastructure/ddns/seal-credentials.sh`.
3. Public ingress and homepage. Written 2026-12-05: Application `traefik-public` (second Traefik, chart 43.1.0,
   ingress class `public`, MetalLB `10.0.0.244`, Ingress provider only, no dashboard) and Application `web`
   (`infrastructure/web`: single-replica hardened nginx with a placeholder page, Ingress, Certificate).
   Done 2026-12-11: Certificate on `letsencrypt-prod`, and the UniFi port forward `homepage-https` (WAN1 TCP 443 to
   `10.0.0.244`, nothing else; UniFi added the matching External -> Servers allow rule itself). The apex answers
   from the LAN (hairpin NAT works). The homepage bans robots: `robots.txt`, `X-Robots-Tag` and a 403 for crawler
   user agents (this stops honest crawlers only, so nothing private goes on a public page; children's photos are
   never linked publicly). The bundled Traefik (class `traefik`, `10.0.0.240`) is the default class, so
   an Ingress is public only if it says `ingressClassName: public`.
4. Public vs private is decided by exposure, not by node: public namespaces are labelled
   `homelab/exposure: public`, are default-deny in both directions (`web`) and only allow the public Traefik in;
   pods run non-root, read-only, no service account token. Nodes stay uniform so draining and kured keep working.
   Accepted: public pods share a node kernel with other workloads (a sandboxed runtime could close that later).
5. cert-manager with DNS-01 via Route53 (separate IAM user, TXT records only) for browser-trusted certs on
   internal services as well. Deployed 2026-12-05: Applications `cert-manager` (chart v1.21.3) and
   `cert-manager-config` (`infrastructure/cert-manager`: `letsencrypt-staging` and `letsencrypt-prod`
   ClusterIssuers, both `Ready`). The homepage Certificate (step 3) is the first user, on staging. To re-seal on a rebuild: IAM user
   with `infrastructure/cert-manager/iam-policy.json`, keys in `.secrets/cert-manager-route53.env`, then run
   `infrastructure/cert-manager/seal-credentials.sh`.

## Working on another machine

- Git identity is repo-local, not global. Set it again after cloning:
  `git config user.name ...` and `git config user.email ...` (use the personal address, not a work one).
- `pre-commit install` after cloning; needs `pre-commit` and `gitleaks`.
- Not in git, recreate or copy as needed: `ansible/inventory/hosts.yml`, `.secrets/k3s_token`
  (regenerated by the playbook if missing, but a new token means re-joining nodes), `kubeconfig`.
