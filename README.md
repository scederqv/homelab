# homelab

k3s cluster on HP ProDesk 400 G6 Minis (+ Raspberry Pi 4), managed with Ansible and Argo CD.

## Layout

| Path | Purpose |
|------|---------|
| `ansible/` | Bare-metal layer: OS prep and k3s install |
| `bootstrap/` | One-time: install Argo CD and the root Application |
| `clusters/home/` | Root app-of-apps / ApplicationSets for this cluster |
| `infrastructure/` | Cluster services: cert-manager, ingress, MetalLB, sealed-secrets, monitoring |
| `apps/` | Workloads |

## Flow

1. Install Debian stable (minimal, SSH server only) on each node, with SSH key access.
2. `ansible/`: prepare nodes and install k3s.
3. `bootstrap/`: install Argo CD, apply the root Application.
4. Argo CD syncs `clusters/home/`, which pulls in `infrastructure/` then `apps/`.

## Install

### Workstation tools

Needed on the machine you run Ansible and `kubectl` from: `ansible`, `kubectl`, `helm`, `kubeseal`,
`pre-commit` and `gitleaks` (and `ansible-lint` if you edit the playbooks).

```sh
# macOS
brew install ansible ansible-lint kubectl helm kubeseal pre-commit gitleaks

# Debian/Ubuntu/WSL: pipx for the Python tools, release binaries for the rest into ~/.local/bin
sudo apt install pipx sshpass
pipx install --include-deps ansible
pipx install ansible-lint && pipx inject ansible-lint ansible   # lint needs the collections
pipx install pre-commit
```

Then set the repo-local git identity (personal address) and enable the hooks: `git config user.name ...`,
`git config user.email ...`, `pre-commit install`.

### 1. Install Debian on each node

Debian 13 (stable) netinst, one node at a time:

- **Hostname:** `trogdor1`, `trogdor2`, ... (it becomes the Kubernetes node name, use 01, 02 etc if you
  think there is the slightest risk you will exceed 9 nodes). Use DHCP and give each
  node a fixed address with a DHCP reservation in the router: the kubeconfig and the agents' join URL
  use the server's address.
- **Root password:** leave it empty so your user gets `sudo`. If you set one anyway, see step 2.
- **Partitioning:** guided, entire disk, **LVM, not encrypted**. An encrypted disk waits for a passphrase
  on every boot, so a headless node never comes back after a reboot. Give root most of the disk and
  **no swap**: the kubelet refuses to run with swap, and `prepare.yml` turns it off but does not free the
  logical volume. Space left unallocated in the volume group can become a separate volume later.
- **Software selection:** untick "Debian desktop environment" and "GNOME" (they are separate boxes) and
  keep only "SSH server" and "standard system utilities".

### 2. Access from the workstation

```sh
ssh-copy-id <user>@<node-ip>      # repeat per node; uses your default key
ssh <user>@<node-ip> 'sudo -n true && echo ok'
```

Ansible needs passwordless `sudo`. If the installer was given a root password, run once on the node as root:

```sh
apt install -y sudo && usermod -aG sudo <user>
echo '<user> ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-<user> && chmod 0440 /etc/sudoers.d/90-<user>
visudo -c
```

### 3. Inventory and node prep

```sh
cd ansible
ansible-galaxy collection install -r requirements.yml
cp inventory/hosts.yml.example inventory/hosts.yml      # git-ignored; set ansible_user and ansible_host
ansible all -m ping
ansible-playbook playbooks/prepare.yml --check --diff   # dry run
ansible-playbook playbooks/prepare.yml
```

The first server goes in `k3s_server`, the rest in `k3s_agent` (see `ansible/README.md` for HA).
`prepare.yml` is idempotent and reboots a node only if a newer kernel was installed.

### 4. k3s

```sh
ansible-playbook playbooks/k3s.yml
KUBECONFIG=../kubeconfig kubectl get nodes
```

This generates the join token in `ansible/.secrets/k3s_token` (git-ignored) and writes `kubeconfig` to the
repo root. If k3s was already installed on a node by hand, the playbook's new token will not match its
datastore ("bootstrap data already found and encrypted with different token"). Either copy the node's
token (`/var/lib/rancher/k3s/server/token`) into `ansible/.secrets/k3s_token` before running, or remove
k3s from the node first with `/usr/local/bin/k3s-uninstall.sh`.

### 5. Argo CD

```sh
cd ../bootstrap && ./install.sh
```

Argo CD then syncs `clusters/home/` from `main` and manages itself. Check with `kubectl get applications -n argocd`.

### 6. After the first install

Back up the Sealed Secrets controller key outside the repo, and change or disable the Argo CD admin
password. See `docs/roadmap.md` for the full list.

## Secrets

This repo is public. Never commit plaintext secrets.

- **Kubernetes secrets:** [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets). Only ciphertext is committed; the controller's private key is backed up outside the repo.
- **Ansible secrets:** generated at run time, or encrypted with `ansible-vault`/SOPS. The real `inventory/hosts.yml` is git-ignored.
- **Guardrails:** `gitleaks` + `detect-private-key` via pre-commit, plus GitHub secret scanning and push protection.

Enable the hooks after cloning:

```sh
pre-commit install
```
