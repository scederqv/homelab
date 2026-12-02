# ansible

Node prep and k3s install.

## Planned playbooks (`playbooks/`)

- `prepare.yml`: packages, unattended-upgrades, swap off, sysctl/kernel modules, time sync, firewall
- `k3s.yml`: install k3s server(s) and agent(s), fetch kubeconfig
- `upgrade.yml`: rolling OS/k3s upgrades

Consider using `k3s-io/k3s-ansible` as a base or reference rather than writing the k3s role from scratch.

## Usage

```sh
cp inventory/hosts.yml.example inventory/hosts.yml   # edit
ansible all -m ping
ansible-playbook playbooks/prepare.yml
```
