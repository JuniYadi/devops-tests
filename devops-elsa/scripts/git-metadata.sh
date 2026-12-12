#!/bin/sh
# Sourced on the host from the project root.
fail() { echo "ERROR: $*" >&2; exit 1; }

resolve_git_metadata() {
  repo_url=${REPO_URL:-}
  revision=${TARGET_REVISION:-}
  chart_path=${CHART_PATH:-}
  image=${QUOTE_IMAGE:-}
  [ -n "$repo_url" ] || repo_url=$(git remote get-url origin 2>/dev/null || true)
  [ -n "$revision" ] || revision=$(git rev-parse --verify HEAD 2>/dev/null || true)
  [ -n "$repo_url" ] || fail 'Set REPO_URL or configure an origin remote on the host.'
  [ -n "$revision" ] || fail 'Set TARGET_REVISION or commit a Git HEAD on the host.'
  case "$repo_url" in
    git@github.com:*) repo_url=https://github.com/${repo_url#git@github.com:} ;;
  esac
  if [ -z "$chart_path" ]; then
    prefix=$(git rev-parse --show-prefix 2>/dev/null) || fail 'Set CHART_PATH when the project is not in a Git checkout.'
    chart_path=${prefix}chart
  fi
  if [ -z "$image" ]; then
    sha=$(git rev-parse --verify "${revision}^{commit}" 2>/dev/null || true)
    if [ -z "$sha" ]; then
      case "$revision" in *[!0-9a-f]*|'') ;; *) if [ "${#revision}" -eq 40 ]; then sha=$revision; fi ;; esac
    fi
    [ -n "$sha" ] || fail 'Cannot resolve TARGET_REVISION to a Git commit SHA; set QUOTE_IMAGE to a published SHA-tagged image.'
    case "$repo_url" in
      https://github.com/*) github_path=${repo_url#https://github.com/} ;;
      ssh://git@github.com/*) github_path=${repo_url#ssh://git@github.com/} ;;
      *) fail 'Cannot derive a GHCR image from REPO_URL; set QUOTE_IMAGE explicitly.' ;;
    esac
    github_path=${github_path%.git}
    case "$github_path" in
      */*) owner=${github_path%%/*}; repository=${github_path#*/} ;;
      *) fail 'GitHub REPO_URL must contain an owner and repository.' ;;
    esac
    case "$owner/$repository" in ''|/*|*/|*/*/*|*[!A-Za-z0-9._/-]*) fail 'GitHub REPO_URL must contain an owner and repository.' ;; esac
    image=ghcr.io/$(printf '%s/%s' "$owner" "$repository" | tr '[:upper:]' '[:lower:]'):$sha
  fi
}
