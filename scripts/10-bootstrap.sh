#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  exec docker compose exec -T toolbox /workspace/scripts/10-bootstrap.sh "$@"
fi

exec 9>/state/bootstrap.lock
flock 9

cluster=devops-assignment
k3s_image=rancher/k3s:v1.37.3-k3s1
network=k3d-$cluster
image_volume=k3d-$cluster-images
server=k3d-$cluster-server-0
http_port=${INGRESS_HTTP_PORT:-8080}
https_port=${INGRESS_HTTPS_PORT:-8443}
expected="http=$http_port https=$https_port"
label=devops-assignment.bootstrap-owner

# Both the network and every node carry a random token persisted before create.
# A similarly named resource without the token is never adopted or deleted.
verify_owned_resources() {
  if docker network inspect "$network" >/dev/null 2>&1 &&
    [ "$(docker network inspect -f "{{index .Labels \"$label\"}}" "$network")" != "$token" ]; then
    echo "Network $network is not owned by this bootstrap state; refusing to modify it." >&2
    exit 1
  fi
  if docker volume inspect "$image_volume" >/dev/null 2>&1 &&
    [ "$(docker volume inspect -f "{{index .Labels \"$label\"}}" "$image_volume")" != "$token" ]; then
    echo "Volume $image_volume is not owned by this bootstrap state; refusing to modify it." >&2
    exit 1
  fi
  containers=$({ docker ps -aq --filter "name=^/k3d-$cluster-"; docker ps -aq --filter "label=k3d.cluster=$cluster"; } | sort -u)
  for container in $containers; do
    if [ "$(docker inspect -f "{{index .Config.Labels \"$label\"}}" "$container")" != "$token" ]; then
      echo "A container for $cluster is not owned by this bootstrap state; refusing to modify it." >&2
      exit 1
    fi
  done
  tools_image=devops-assignment-k3d-tools:$token
  if docker image inspect "$tools_image" >/dev/null 2>&1 &&
    [ "$(docker image inspect -f "{{index .Config.Labels \"$label\"}}" "$tools_image")" != "$token" ]; then
    echo "Tools image $tools_image is not owned by this bootstrap state; refusing to modify it." >&2
    exit 1
  fi
}

ensure_tools_image() {
  if ! docker image inspect "$tools_image" >/dev/null 2>&1; then
    # k3d recreates its tools node without --runtime-label. Image labels are
    # inherited by every tools container, including replacements.
    tools_version=$(k3d version | awk '/^k3d version / { sub(/^v/, "", $3); print $3; exit }')
    printf 'FROM ghcr.io/k3d-io/k3d-tools:%s\nLABEL %s=%s\n' "$tools_version" "$label" "$token" |
      docker build -t "$tools_image" - >/dev/null
  fi
  export K3D_IMAGE_TOOLS="$tools_image"
}

remove_owned_resources() {
  verify_owned_resources
  if docker network inspect "$network" >/dev/null 2>&1 &&
    [ "$(docker inspect -f "{{if index .NetworkSettings.Networks \"$network\"}}yes{{end}}" "$HOSTNAME")" = yes ]; then
    docker network disconnect "$network" "$HOSTNAME"
  fi
  if [ -n "$containers" ]; then
    # Only token-verified containers are removed; -v removes their anonymous volumes.
    docker rm -fv $containers >/dev/null
  fi
  if docker network inspect "$network" >/dev/null 2>&1; then
    docker network rm "$network" >/dev/null
  fi
  if docker volume inspect "$image_volume" >/dev/null 2>&1; then
    docker volume rm "$image_volume" >/dev/null
  fi
  if docker image inspect "$tools_image" >/dev/null 2>&1; then
    docker image rm "$tools_image" >/dev/null
  fi
}

if [ "${1:-}" = --cleanup ]; then
  if [ -f /state/cluster.pending ]; then
    state=/state/cluster.pending
  elif [ -f /state/cluster ]; then
    state=/state/cluster
  else
    echo "No bootstrap ownership state; refusing to delete cluster $cluster." >&2
    exit 1
  fi
  token=$(sed -n '2p' "$state")
  if [ -z "$token" ]; then
    echo "Legacy state has no resource ownership token; inspect and remove its cluster manually." >&2
    exit 1
  fi
  remove_owned_resources
  rm -f /state/cluster /state/cluster.pending /state/kubeconfig
  exit 0
fi

if [ -f /state/cluster.pending ]; then
  if [ "$(sed -n '1p' /state/cluster.pending)" != "$expected" ]; then
    echo "Incomplete cluster has different ingress ports; restore the original ports before retrying." >&2
    exit 1
  fi
  token=$(sed -n '2p' /state/cluster.pending)
  if [ -z "$token" ]; then
    echo "Incomplete cluster ownership state is invalid; refusing to modify resources." >&2
    exit 1
  fi
  echo "Removing resources from interrupted cluster creation"
  remove_owned_resources
  rm -f /state/cluster.pending
fi

if [ -f /state/cluster ]; then
  if [ "$(sed -n '1p' /state/cluster)" != "$expected" ]; then
    echo "Cluster $cluster ingress ports differ from bootstrap state; refusing to modify it." >&2
    exit 1
  fi
  token=$(sed -n '2p' /state/cluster)
  if [ -z "$token" ]; then
    echo "Legacy state has no resource ownership token; inspect and remove its cluster manually." >&2
    exit 1
  fi
  verify_owned_resources
  if ! docker inspect "$server" >/dev/null 2>&1; then
    echo "Owned cluster $cluster is incomplete; run bootstrap with --cleanup before recreating it." >&2
    exit 1
  fi
  if ! server_image=$(docker inspect -f '{{.Config.Image}}' "$server"); then
    echo "Cannot inspect the image of $server; refusing to reuse cluster $cluster." >&2
    exit 1
  fi
  if [ "$server_image" != "$k3s_image" ]; then
    echo "Cluster $cluster uses $server_image, not $k3s_image. Run ./scripts/10-bootstrap.sh --cleanup before recreating it; cleanup deletes the cluster and its workloads." >&2
    exit 1
  fi
  ensure_tools_image
  echo "Reusing cluster $cluster"
  # k3d starts stopped nodes and waits for the server, with an explicit deadline.
  if [ -n "$(docker ps -aq --filter "name=^/k3d-$cluster-" --filter status=exited --filter status=created)" ]; then
    k3d cluster start "$cluster" --wait --timeout 300s
  fi
else
  if docker network inspect "$network" >/dev/null 2>&1 ||
    docker volume inspect "$image_volume" >/dev/null 2>&1 ||
    [ -n "$(docker ps -aq --filter "name=^/k3d-$cluster-")" ] ||
    [ -n "$(docker ps -aq --filter "label=k3d.cluster=$cluster")" ]; then
    echo "Cluster or network $cluster already exists without ownership state; refusing to modify it." >&2
    exit 1
  fi
  token=$(cat /proc/sys/kernel/random/uuid)
  printf '%s\n%s\n' "$expected" "$token" > /state/cluster.pending.tmp
  mv /state/cluster.pending.tmp /state/cluster.pending
  docker network create --label "$label=$token" "$network" >/dev/null
  docker volume create --label "$label=$token" "$image_volume" >/dev/null
  verify_owned_resources
  ensure_tools_image
  echo "Creating cluster $cluster"
  k3d cluster create "$cluster" --image "$k3s_image" --agents 4 --wait --timeout 300s \
    --network "$network" --runtime-label "$label=$token@all" \
    --port "$http_port:80@loadbalancer" \
    --port "$https_port:443@loadbalancer" \
    --k3s-arg "--tls-san=k3d-$cluster-serverlb@server:0"
  mv /state/cluster.pending /state/cluster
fi

for mapping in "80/tcp:$http_port" "443/tcp:$https_port"; do
  container_port=${mapping%:*}
  host_port=${mapping##*:}
  if ! docker port "k3d-$cluster-serverlb" "$container_port" | awk -F: -v port="$host_port" '$NF == port { found = 1 } END { exit !found }'; then
    echo "Cluster $cluster does not publish $container_port on host port $host_port." >&2
    exit 1
  fi
done

if [ "$(docker inspect -f "{{if index .NetworkSettings.Networks \"$network\"}}yes{{end}}" "$HOSTNAME")" != yes ]; then
  docker network connect "$network" "$HOSTNAME"
fi
k3d kubeconfig get "$cluster" > "$KUBECONFIG"
kubectl config set-cluster "k3d-$cluster" --server="https://k3d-$cluster-serverlb:6443" >/dev/null

if ! timeout 300 sh -c 'until kubectl --request-timeout=5s get --raw=/readyz >/dev/null 2>&1; do sleep 2; done'; then
  echo "Timed out after 300s waiting for the Kubernetes API." >&2
  exit 1
fi
for index in 0 1 2 3; do
  kubectl wait --for=condition=Ready "node/k3d-$cluster-agent-$index" --timeout=300s
done
kubectl wait --for=condition=Ready "node/$server" --timeout=300s
sh /workspace/troubleshoot/prepare.sh

attempt=0
until kubectl -n kube-system get deployment traefik >/dev/null 2>&1; do
  pressured=$(kubectl get nodes --no-headers -o 'custom-columns=NAME:.metadata.name,DISK:.status.conditions[?(@.type=="DiskPressure")].status' | awk '$2 == "True" { printf "%s ", $1 }')
  if [ -n "$pressured" ]; then
    echo "Nodes have DiskPressure ($pressured); free space in Docker's storage before retrying bootstrap." >&2
    exit 1
  fi
  attempt=$((attempt + 1))
  if [ "$attempt" -ge 60 ]; then
    echo "Timed out waiting for the Traefik ingress deployment." >&2
    exit 1
  fi
  sleep 5
done
kubectl -n kube-system rollout status deployment/traefik --timeout=300s
