#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  . ./scripts/git-metadata.sh
  resolve_git_metadata
  REPO_URL=$repo_url TARGET_REVISION=$revision QUOTE_IMAGE=$image CHART_PATH=$chart_path
  export REPO_URL TARGET_REVISION QUOTE_IMAGE CHART_PATH
  ./scripts/10-bootstrap.sh
  ./scripts/20-deploy.sh
  ./scripts/25-reclaim-drill.sh
  ./scripts/30-troubleshoot.sh
else
  /workspace/scripts/10-bootstrap.sh
  /workspace/scripts/20-deploy.sh
  /workspace/scripts/25-reclaim-drill.sh
  /workspace/scripts/30-troubleshoot.sh
fi
