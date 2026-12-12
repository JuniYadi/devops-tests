#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  exec docker compose exec -T -e DRILL_INGRESS_URL="${DRILL_INGRESS_URL:-}" toolbox /workspace/scripts/25-reclaim-drill.sh "$@"
fi

fail() { echo "ERROR: $*" >&2; exit 1; }
selector='app.kubernetes.io/name=quote-api,app.kubernetes.io/instance=quote-api'
ingress_url=${DRILL_INGRESS_URL:-http://k3d-devops-assignment-serverlb/api/quote}

# Wait for HPA to establish its minimum before attempting voluntary evictions.
attempt=0
while :; do
  available=$(kubectl -n quote-api get deployment quote-api-spot -o jsonpath='{.status.availableReplicas}')
  if [ "${available:-0}" -ge 3 ]; then break; fi
  attempt=$((attempt + 1))
  [ "$attempt" -lt 60 ] || fail 'Three spot-preferred replicas did not become available; check HPA, image pulls and node capacity.'
  sleep 5
done
kubectl -n quote-api rollout status deployment/quote-api-on-demand --timeout=300s

echo 'Placement before reclaim:'
kubectl get nodes -L acme.io/capacity
kubectl -n quote-api get pods -l "$selector" -o wide
node=
state=$(mktemp -d)
loop_pid=
cleanup() {
  status=$?
  trap - EXIT HUP INT TERM
  if [ -n "$loop_pid" ]; then kill "$loop_pid" 2>/dev/null || true; wait "$loop_pid" 2>/dev/null || true; fi
  if [ -n "$node" ] && ! kubectl uncordon "$node"; then
    echo "ERROR: failed to uncordon $node; manual intervention required." >&2
    status=1
  fi
  rm -rf "$state"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for candidate in $(kubectl -n quote-api get pods -l "$selector" -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort -u); do
  capacity=$(kubectl get node "$candidate" -o jsonpath='{.metadata.labels.acme\.io/capacity}')
  unschedulable=$(kubectl get node "$candidate" -o jsonpath='{.spec.unschedulable}')
  if [ "$capacity" != spot ] || [ "$unschedulable" = true ]; then continue; fi
  # Prevent new workloads from being scheduled while checking the candidate.
  node=$candidate
  kubectl cordon "$node"
  # DaemonSets and mirror pods are not evicted by drain. Any other non-app
  # pod could be a singleton ingress, DNS, or GitOps component.
  pods=$(kubectl get pods -A --field-selector "spec.nodeName=$candidate" -o jsonpath='{range .items[*]}{.metadata.namespace}{"|"}{.metadata.ownerReferences[0].kind}{"|"}{.metadata.labels.app\.kubernetes\.io/name}{"|"}{.metadata.labels.app\.kubernetes\.io/instance}{"|"}{.metadata.annotations.kubernetes\.io/config\.mirror}{"\n"}{end}')
  if printf '%s\n' "$pods" | awk -F '|' 'NF > 1 && $2 != "DaemonSet" && $5 == "" && !($1 == "quote-api" && $3 == "quote-api" && $4 == "quote-api") { unsafe = 1 } END { exit !unsafe }'; then
    echo "Skipping $candidate: it has other evictable workloads."
    kubectl uncordon "$node"
    node=
    continue
  fi
  break
done
[ -n "$node" ] || fail 'No schedulable spot node running quote-api is free of other evictable workloads; cannot safely demonstrate spot reclaim.'

# Fail rather than hide even a single failed request during the drain.
curl -fsS --max-time 5 "$ingress_url" >/dev/null || fail "Ingress is unreachable at $ingress_url"
(
  while :; do
    if curl -fsS --max-time 5 "$ingress_url"; then
      printf '\nIngress request succeeded\n'
    else
      echo 'Ingress request failed during reclaim' >&2
      : > "$state/failed"
    fi
    sleep 1
  done
) &
loop_pid=$!
echo "Draining spot node $node"
kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout=300s
kubectl -n quote-api rollout status deployment/quote-api-spot --timeout=300s
kubectl -n quote-api rollout status deployment/quote-api-on-demand --timeout=300s
echo 'Placement after reclaim:'
kubectl -n quote-api get pods -l "$selector" -o wide
curl -fsS --max-time 5 "$ingress_url"
printf '\n'
kill "$loop_pid" 2>/dev/null || true
wait "$loop_pid" 2>/dev/null || true
loop_pid=
[ ! -f "$state/failed" ] || fail 'One or more ingress requests failed during reclaim.'
echo "Reclaim drill succeeded; uncordoning $node."
