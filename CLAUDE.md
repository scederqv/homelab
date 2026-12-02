# homelab

k3s homelab managed with Ansible (node prep) and Argo CD (GitOps). Public repo.

Read `docs/architecture.md` for the design and `docs/roadmap.md` for decisions, status and next steps.

## Rules

- This repo is public. Never commit secrets, plaintext Kubernetes Secrets, the real
  `ansible/inventory/hosts.yml`, kubeconfigs, age keys, or the public WAN IP. Use Sealed Secrets.
- Use the personal git identity (repo-local config), never a work email.
- Pin chart versions. Argo CD's version lives in two places: `bootstrap/install.sh` and
  `clusters/home/apps/argocd.yaml`. Bump both.
- Nothing is exposed publicly by default. Any new ingress is internal-only unless explicitly decided.
- Create a namespace with the app that needs it, with default-deny NetworkPolicies.
