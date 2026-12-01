#!/usr/bin/env bash
set -euo pipefail
# On the MicroK8s host use its bundled client; elsewhere use the exported context.
if command -v microk8s >/dev/null 2>&1; then
  K=(microk8s kubectl)
else
  if ! command -v kubectl >/dev/null 2>&1; then
    echo "Install kubectl and import your MicroK8s kubeconfig before continuing." >&2
    exit 1
  fi
  CONTEXT="${MICROK8S_CONTEXT:-microk8s}"
  K=(kubectl --context "$CONTEXT")
fi
echo "Checking the MicroK8s cluster (no EKS dependencies)."
"${K[@]}" get nodes
"${K[@]}" wait --for=condition=Ready nodes --all --timeout=180s
"${K[@]}" create namespace argocd --dry-run=client -o yaml | "${K[@]}" apply -f -
"${K[@]}" create namespace gitops-demo --dry-run=client -o yaml | "${K[@]}" apply -f -
"${K[@]}" apply --server-side -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.5.6/manifests/install.yaml
"${K[@]}" -n argocd wait --for=condition=Available deployment --all --timeout=600s
"${K[@]}" -n argocd rollout status statefulset/argocd-application-controller --timeout=600s
echo "Argo CD installed. Keep the UI local: kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "Read argo/README.md for the initial password, Helm lesson, and GitOps setup."
