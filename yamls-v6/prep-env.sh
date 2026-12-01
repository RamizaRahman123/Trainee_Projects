#!/usr/bin/env bash
# prep-env.sh — make the cluster ready for the classroom YAML demos.
#
#   chmod +x prep-env.sh create-dev-user.sh deploy.sh
#   ./prep-env.sh
#
# What this does:
#   1. Wait until kubectl can talk to the cluster
#   2. Create host folders used by static PV / hostPath / DaemonSet
#   3. Apply foundation manifests (StorageClass, PV)
set -euo pipefail

K="kubectl"
HERE="$(cd "$(dirname "$0")" && pwd)"
STORE="/var/snap/microk8s/common/academy-storage"

need_kubectl() {
  if ! command -v kubectl >/dev/null 2>&1; then
    echo "kubectl not found. Install kubectl and set KUBECONFIG for this cluster."
    exit 1
  fi
}

echo "==> Waiting for the cluster (kubectl)"
need_kubectl
kubectl get nodes >/dev/null
kubectl wait --for=condition=Ready nodes --all --timeout=180s >/dev/null 2>&1 || true

echo "==> Cluster addons expected: CoreDNS, a hostpath StorageClass, Ingress, RBAC"

echo "==> Creating hostPath / PV directories"
sudo mkdir -p \
  "$STORE/pv1" \
  "$STORE/hostpath-demo" \
  "$STORE/node-agent"
sudo chmod -R 0777 "$STORE"

echo "==> Waiting for StorageClass and CoreDNS"
for i in $(seq 1 30); do
  if $K get sc >/dev/null 2>&1 \
     && $K -n kube-system get pods -l k8s-app=kube-dns --no-headers 2>/dev/null | grep -q Running; then
    break
  fi
  sleep 2
done

echo "==> Applying foundation YAML (namespace-independent / cluster pieces first)"
$K apply -f "$HERE/11-storageclass.yaml"
$K apply -f "$HERE/12-pv.yaml"

echo
echo "Cluster primitives:"
$K get sc
$K get pv
echo
$K -n kube-system get pods -l k8s-app=kube-dns
echo
$K -n ingress get pods 2>/dev/null || echo "(ingress pods appear in namespace 'ingress')"
echo
echo "Next:"
echo "  ./deploy.sh up                         # workloads + ConfigMap/Secret/PVC/Ingress/DNS demo"
echo "  sudo ./create-dev-user.sh alice alice-lab   # SSH user + namespace-scoped kubeconfig"
echo
echo "Quick checks:"
echo "  kubectl get nodes"
echo "  kubectl get sc,pv"
echo
echo "After ./deploy.sh up, from this workstation:"
echo "  curl http://localhost:30080            # web (NodePort)"
echo "  curl http://localhost:80               # ingress"
