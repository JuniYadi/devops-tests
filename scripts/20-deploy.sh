#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  . ./scripts/git-metadata.sh
  resolve_git_metadata
  exec docker compose exec -T -e REPO_URL="$repo_url" -e TARGET_REVISION="$revision" \
    -e QUOTE_IMAGE="$image" -e CHART_PATH="$chart_path" toolbox /workspace/scripts/20-deploy.sh "$@"
fi

fail() { echo "ERROR: $*" >&2; exit 1; }
[ -n "${REPO_URL:-}" ] || fail 'Set REPO_URL to the reachable Git repository URL (or configure the origin remote on the host).'
[ -n "${TARGET_REVISION:-}" ] || fail 'Set TARGET_REVISION to a published commit or configure a committed Git HEAD on the host.'
[ -n "${QUOTE_IMAGE:-}" ] || fail 'Set QUOTE_IMAGE to the published public GHCR image tagged with its git SHA, e.g. ghcr.io/owner/image:<sha>.'
CHART_PATH=${CHART_PATH:-chart}
printf '%s\n' "$CHART_PATH" | grep -Eq '^[A-Za-z0-9._/-]+$' || fail 'CHART_PATH contains invalid characters.'
printf '%s\n' "$REPO_URL" | grep -Eq '^(https://|ssh://)[A-Za-z0-9._/@:-]+$' || fail 'REPO_URL must be an HTTPS or ssh:// Git URL without credentials in the URL.'
printf '%s\n' "$TARGET_REVISION" | grep -Eq '^[A-Za-z0-9._/-]+$' || fail 'TARGET_REVISION contains invalid characters.'
printf '%s\n' "$QUOTE_IMAGE" | grep -Eq '^ghcr\.io/[a-z0-9._/-]+:[0-9a-f]{7,40}$' || fail 'QUOTE_IMAGE must be a GHCR image tagged with a 7–40 character lowercase git SHA.'

argocd_version=v3.6.6
argocd_target=${argocd_version#v}
argocd_major=${argocd_target%%.*}
argocd_target_rest=${argocd_target#*.}
argocd_minor=${argocd_target_rest%%.*}
if ! argocd_namespace=$(kubectl get namespace argocd --ignore-not-found -o name); then
  fail 'Cannot determine whether the argocd namespace exists; refusing to install Argo CD.'
fi
if [ -n "$argocd_namespace" ]; then
  for workload in deployment/argocd-server deployment/argocd-repo-server \
    deployment/argocd-applicationset-controller deployment/argocd-notifications-controller \
    statefulset/argocd-application-controller; do
    if ! existing=$(kubectl -n argocd get "$workload" --ignore-not-found -o name); then
      fail "Cannot inspect $workload; refusing to install Argo CD $argocd_version."
    fi
    [ -n "$existing" ] || continue
    if ! image=$(kubectl -n argocd get "$workload" -o jsonpath='{.spec.template.spec.containers[0].image}'); then
      fail "Cannot read the image of $workload; refusing to install Argo CD $argocd_version."
    fi
    tag=${image%@*}
    tag=${tag##*:}
    printf '%s\n' "$tag" | grep -Eq '^v?[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$' || \
      fail "Cannot determine the Argo CD version from $workload image '$image'; refusing to install $argocd_version."
    version=${tag#v}
    major=${version%%.*}
    rest=${version#*.}
    minor=${rest%%.*}
    if [ "$major" -ne "$argocd_major" ]; then
      fail "Argo CD $tag is installed in $workload; refusing a major-version change to $argocd_version. Follow the official upgrade or downgrade procedure."
    fi
    if [ "$minor" -gt "$argocd_minor" ]; then
      fail "Argo CD $tag is installed in $workload; refusing a downgrade to $argocd_version. Follow the official downgrade procedure."
    fi
  done
fi
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --server-side -n argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/$argocd_version/manifests/install.yaml"
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl create namespace quote-api --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: quote-api
  namespace: argocd
spec:
  project: default
  source:
    repoURL: "$REPO_URL"
    targetRevision: "$TARGET_REVISION"
    path: "$CHART_PATH"
    helm:
      releaseName: quote-api
      parameters:
        - name: image
          value: "$QUOTE_IMAGE"
  destination:
    server: https://kubernetes.default.svc
    namespace: quote-api
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
EOF

if ! kubectl -n argocd wait application/quote-api --for=jsonpath='{.status.sync.status}'=Synced --timeout=300s; then
  kubectl -n argocd describe application quote-api >&2 || true
  fail "ArgoCD could not sync. Publish the requested revision including $CHART_PATH and configure ArgoCD credentials if the repository is private."
fi
for pool in on-demand spot; do
  if ! kubectl -n quote-api rollout status "deployment/quote-api-$pool" --timeout=300s; then
    fail "Deployment $pool did not become ready; check node labels and public GHCR image availability."
  fi
done
kubectl -n quote-api get deployments,hpa,pdb,pods -o wide
