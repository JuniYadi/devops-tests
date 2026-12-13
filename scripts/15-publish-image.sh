#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" = 1 ]; then
  echo 'ERROR: Run this script on the host from a Git checkout with Docker buildx and GHCR access.' >&2
  exit 1
fi
cd "$(dirname "$0")/.."
. ./scripts/git-metadata.sh
sha=$(git rev-parse --verify 'HEAD^{commit}' 2>/dev/null) || fail 'A committed Git HEAD is required to publish an image.'
TARGET_REVISION=$sha
resolve_git_metadata
case "$image" in
  ghcr.io/*:"$sha") ;;
  *) fail 'QUOTE_IMAGE must be a GHCR image tagged with the full SHA of HEAD.' ;;
esac
prefix=$(git rev-parse --show-prefix) || fail 'The project must be in a Git checkout.'
context=$(mktemp -d)
cleanup() { rm -rf "$context"; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Build the committed tree, not uncommitted host files, so the tag identifies the contents.
if [ -n "$prefix" ]; then
  git archive HEAD -- "$prefix" | tar -x -C "$context"
else
  git archive HEAD | tar -x -C "$context"
fi
echo "Publishing $image for linux/amd64 and linux/arm64; Docker must already be authenticated to GHCR."
docker buildx build --platform linux/amd64,linux/arm64 --tag "$image" --push "$context/$prefix"
echo 'Ensure the GHCR package is public before running the deployment.'
