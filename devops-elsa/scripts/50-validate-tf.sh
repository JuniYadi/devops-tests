#!/bin/sh
set -eu

if [ "${TOOLBOX_CONTAINER:-}" != 1 ]; then
  cd "$(dirname "$0")/.."
  exec docker compose exec -T toolbox /workspace/scripts/50-validate-tf.sh "$@"
fi

# /workspace/iac is a read-only mount: validate a copy under /tmp.
work=$(mktemp -d /tmp/iac.XXXXXX)
trap 'rm -rf "$work"' EXIT INT TERM
cp -R /workspace/iac/. "$work/"
export TF_DATA_DIR="$work/.tfdata"

terraform -chdir="$work" fmt -check -recursive
terraform -chdir="$work/cloudflare" init -backend=false -input=false
terraform -chdir="$work/cloudflare" validate
