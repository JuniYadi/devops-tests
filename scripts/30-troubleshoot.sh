#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  exec docker compose exec -T toolbox /workspace/scripts/30-troubleshoot.sh "$@"
fi

kubectl apply -f /workspace/troubleshoot/fixed-app.yaml
exec sh /workspace/troubleshoot/verify.sh
