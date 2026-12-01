#!/usr/bin/env bash
# Usage: ./deploy.sh [up|status|down]     (run in the folder with the .yaml files)
# Run ./prep-env.sh once per machine (addons + host folders + StorageClass/PV).
set -e
K="kubectl"
NS=manifest-demo
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
case "${1:-up}" in
  up)
    if [[ -x "$HERE/prep-env.sh" ]]; then
      "$HERE/prep-env.sh"
    fi
    $K create namespace $NS --dry-run=client -o yaml | $K apply -f -
    shopt -s nullglob
    for f in 0*.yaml; do echo "--> $f"; $K apply -n $NS -f "$f"; done
    echo; $K get all,pvc,ingress,networkpolicy,sa -n $NS
    echo; $K get pv,sc
    echo
    echo "Open from this workstation (browser or curl):"
    echo "  hello-pod        curl http://localhost:30082"
    echo "  web deployment   curl http://localhost:30080"
    echo "  ports-demo       curl http://localhost:30081"
    echo "  statefulset      curl http://localhost:30083"
    echo "  daemonset        curl http://localhost:30084"
    echo "  volumes-demo     curl http://localhost:30085"
    echo "  dns-test         curl http://localhost:30086"
    echo "  pvc-demo         curl http://localhost:30087"
    echo "  rbac-allowed     curl http://localhost:30088"
    echo "  rbac-denied      curl http://localhost:30089"
    echo "  configmap-demo   curl http://localhost:30090"
    echo "  secret-demo      curl http://localhost:30091"
    echo "  ingress          curl http://localhost:80"
    echo "  ingress + host   curl http://localhost:80 -H \"Host: web.local\""
    ;;
  status) $K get all,pvc,ingress,networkpolicy -n $NS; $K get pv,sc ;;
  down)   $K delete namespace $NS
          $K delete pv academy-pv-1gi --ignore-not-found
          ;;
  *) echo "Use: $0 [up|status|down]"; exit 1 ;;
esac
