#!/usr/bin/env bash
# Remove everything this project created.
#   scripts/cleanup.sh            stop Compose stack (keeps volumes) + remove K8s resources
#   scripts/cleanup.sh --purge    also delete named volumes (Prometheus/Grafana/Loki/Mailpit data)
source "$(dirname "$0")/lib.sh"

hdr "Kubernetes resources"
$HELM uninstall alloy -n monitoring 2>/dev/null || true
$KUBECTL delete -f kubernetes/workload.yaml --ignore-not-found
$KUBECTL delete -f kubernetes/host-services.yaml --ignore-not-found
$KUBECTL delete -f kubernetes/namespace.yaml --ignore-not-found

hdr "Docker Compose stack"
if [[ "${1:-}" == "--purge" ]]; then
  $COMPOSE down --volumes --remove-orphans
  $DOCKER image rm observability/order-api:1.0.0 2>/dev/null || true
else
  $COMPOSE down --remove-orphans
  echo "Volumes kept. Use --purge to delete stored metrics, logs, dashboards state and mail."
fi
