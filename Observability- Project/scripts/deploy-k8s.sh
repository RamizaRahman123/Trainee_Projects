#!/usr/bin/env bash
# Deploy the Kubernetes part: namespaces, host Services (Loki/Order API), workload, Alloy.
# Requires the Compose stack to be running (Loki must accept pushes).
source "$(dirname "$0")/lib.sh"

ALLOY_CHART_VERSION="${ALLOY_CHART_VERSION:-1.16.0}"
BIND_IP="${PRIVATE_BIND_IP:-172.17.0.1}"

hdr "MicroK8s"
$MK8S status --wait-ready | head -n 4
$KUBECTL get nodes -o wide

hdr "Namespaces, host services (PRIVATE_BIND_IP=$BIND_IP) and workload"
$KUBECTL apply -f kubernetes/namespace.yaml
sed "s/172\.17\.0\.1/${BIND_IP}/g" kubernetes/host-services.yaml | $KUBECTL apply -f -
$KUBECTL apply -f kubernetes/workload.yaml

hdr "Grafana Alloy (Helm chart grafana/alloy $ALLOY_CHART_VERSION)"
$HELM repo add grafana https://grafana.github.io/helm-charts >/dev/null 2>&1 || true
$HELM repo update grafana >/dev/null
$HELM upgrade --install alloy grafana/alloy --version "$ALLOY_CHART_VERSION" \
  --namespace monitoring -f kubernetes/alloy-values.yaml
# Restart so a changed configMap is picked up immediately.
$KUBECTL rollout restart ds/alloy -n monitoring >/dev/null
$KUBECTL rollout status ds/alloy -n monitoring --timeout=180s
$KUBECTL rollout status deploy/order-worker -n order-workload --timeout=180s

hdr "Pods"
$KUBECTL get pods -A -o wide
