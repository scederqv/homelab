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

## Secrets

This repo is public. Never commit plaintext secrets.

- **Kubernetes secrets:** [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets). Only ciphertext is committed; the controller's private key is backed up outside the repo.
- **Ansible secrets:** generated at run time, or encrypted with `ansible-vault`/SOPS. The real `inventory/hosts.yml` is git-ignored.
- **Guardrails:** `gitleaks` + `detect-private-key` via pre-commit, plus GitHub secret scanning and push protection.

Enable the hooks after cloning:

```sh
pre-commit install
```
