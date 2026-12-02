# ansible

Node prep and k3s install.

## Playbooks (`playbooks/`)

- `prepare.yml`: hostname, timezone, apt upgrade, unattended-upgrades, swap off, kernel modules/sysctl, ufw off (if present), reboot if a newer kernel is installed
- `k3s.yml`: install k3s servers then agents, fetch kubeconfig to `../kubeconfig` (git-ignored)
  - 1 server: single-node control plane (SQLite)
  - 2+ servers: HA with embedded etcd (use 3 for quorum); the first server runs `cluster-init`
- Planned: `upgrade.yml` for rolling OS/k3s upgrades

Join token is generated into `../.secrets/k3s_token` (git-ignored). Settings live in `inventory/group_vars/all.yml`.

## Usage

```sh
brew install ansible
ansible-galaxy collection install -r requirements.yml
cp inventory/hosts.yml.example inventory/hosts.yml   # edit
ansible all -m ping
ansible-playbook playbooks/prepare.yml
ansible-playbook playbooks/k3s.yml
KUBECONFIG=../kubeconfig kubectl get nodes
```

## Notes

- ufw is disabled because it conflicts with k3s' iptables rules; firewall at the router for now.
- Pin `k3s_version` in `group_vars/all.yml` once the cluster is up.
- Pi as control plane: set `k3s_server_taint: true`.
