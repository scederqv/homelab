# bootstrap

One-time steps to get Argo CD running and pointed at this repo.

```sh
# after ansible/playbooks/k3s.yml has produced ../kubeconfig
./install.sh
```

This installs Argo CD from the pinned Helm chart and applies `clusters/home/root.yaml`. From then on
Argo CD syncs `clusters/home/apps/` from `main` and manages itself, so changes happen via git, not `helm`.

The repo is public, so Argo CD needs no credentials to pull it.

When bumping Argo CD, change the chart version in both `install.sh` and `clusters/home/apps/argocd.yaml`.
