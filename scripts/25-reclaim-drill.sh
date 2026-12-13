#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  exec docker compose exec -T -e DRILL_INGRESS_URL="${DRILL_INGRESS_URL:-}" toolbox /workspace/scripts/25-reclaim-drill.sh "$@"
fi

fail() { echo "ERROR: $*" >&2; exit 1; }
selector='app.kubernetes.io/name=quote-api,app.kubernetes.io/instance=quote-api'
spot_selector="$selector,app.kubernetes.io/component=spot"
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
# Only a running spot deployment pod can demonstrate a real eviction.
for candidate in $(kubectl -n quote-api get pods -l "$spot_selector" -o jsonpath='{range .items[*]}{.spec.nodeName}{"|"}{.status.phase}{"\n"}{end}' | awk -F '|' '$1 != "" && $2 == "Running" { print $1 }' | sort -u); do
  capacity=$(kubectl get node "$candidate" -o jsonpath='{.metadata.labels.acme\.io/capacity}')
  unschedulable=$(kubectl get node "$candidate" -o jsonpath='{.spec.unschedulable}')
  if [ "$capacity" != spot ] || [ "$unschedulable" = true ]; then continue; fi
  # Prevent new workloads from being scheduled while checking the candidate.
  node=$candidate
  kubectl cordon "$node"
  # The default k3d ingress can be a singleton; evicting it would interrupt
  # traffic. Other workloads may be evicted normally, subject to their PDBs.
  ingress_pods=$(kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik --field-selector "spec.nodeName=$candidate" -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}')
  if printf '%s\n' "$ingress_pods" | awk '$0 != "" && $0 != "Succeeded" && $0 != "Failed" { found = 1 } END { exit !found }'; then
    echo "Skipping $candidate: it hosts an active Traefik ingress pod."
    kubectl uncordon "$node"
    node=
    continue
  fi
  # Recheck after cordoning in case the pod moved during candidate selection.
  candidate_pods=$(kubectl -n quote-api get pods -l "$spot_selector" --field-selector "spec.nodeName=$candidate" -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}')
  if ! printf '%s\n' "$candidate_pods" | grep -qx Running; then
    kubectl uncordon "$node"
    node=
    continue
  fi
  break
done
[ -n "$node" ] || fail 'No schedulable spot node running quote-api without an active Traefik ingress pod was found.'

# A ready replacement must be a new pod, not a replica that was already running
# elsewhere before the drain. Include pending and terminal pods in the snapshot.
kubectl -n quote-api get pods -l "$spot_selector" -o jsonpath='{range .items[*]}{.metadata.uid}{"\n"}{end}' > "$state/before"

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
attempt=0
while :; do
  kubectl -n quote-api get pods -l "$spot_selector" -o jsonpath='{range .items[*]}{.metadata.uid}{"|"}{.spec.nodeName}{"|"}{.status.phase}{"|"}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' > "$state/after"
  if awk -F '|' -v node="$node" 'NR == FNR { before[$1] = 1; next } $1 != "" && !($1 in before) && $2 != "" && $2 != node && $3 == "Running" && $4 == "True" { found = 1 } END { exit !found }' "$state/before" "$state/after"; then
    break
  fi
  attempt=$((attempt + 1))
  [ "$attempt" -lt 60 ] || fail 'No new ready spot-deployment pod was scheduled away from the drained node.'
  sleep 5
done
echo 'Placement after reclaim:'
kubectl -n quote-api get pods -l "$selector" -o wide
curl -fsS --max-time 5 "$ingress_url"
printf '\n'
kill "$loop_pid" 2>/dev/null || true
wait "$loop_pid" 2>/dev/null || true
loop_pid=
[ ! -f "$state/failed" ] || fail 'One or more ingress requests failed during reclaim.'
echo "Reclaim drill succeeded; uncordoning $node."
