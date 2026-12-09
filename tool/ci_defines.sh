#!/usr/bin/env bash
set -euo pipefail
for name in SERVER_URL RELEASE_PUBLIC_KEY BUILD_TAG; do
  if [[ -n "${!name:-}" ]]; then
    printf -- '--dart-define=%s=%s ' "$name" "${!name}"
  fi
done
