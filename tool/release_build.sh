#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="${NULLPEER_BUILD_DIR:-/tmp/nullpeer-build}"

if [[ $# -eq 0 ]]; then
  echo "usage: tool/release_build.sh <flutter build arguments>, e.g. apk --release --split-per-abi"
  exit 1
fi

mkdir -p "$work"
rsync -a --delete \
  --exclude /build/ \
  --exclude /.dart_tool/ \
  --exclude /native/transcriber/build/ \
  --exclude /android/.gradle/ \
  --exclude /android/app/.cxx/ \
  --exclude /linux/flutter/ephemeral/ \
  --exclude /windows/flutter/ephemeral/ \
  "$here/" "$work/app/"

export PUB_CACHE="$work/pub-cache"
cd "$work/app"
flutter pub get > /dev/null
flutter build "$@"

leaks=0
while IFS= read -r -d '' file; do
  if strings "$file" | grep -q -e "$HOME" -e "$here"; then
    echo "local path found in $file"
    leaks=1
  fi
done < <(find build/linux/*/release/bundle build/windows/*/runner/Release -type f -print0 2>/dev/null)
for apk in build/app/outputs/flutter-apk/*.apk; do
  [[ -e "$apk" ]] || continue
  for library in $(unzip -Z1 "$apk" | grep '\.so$'); do
    if unzip -p "$apk" "$library" | strings | grep -q -e "$HOME" -e "$here"; then
      echo "local path found in $apk:$library"
      leaks=1
    fi
  done
done
if [[ $leaks -ne 0 ]]; then
  exit 1
fi
echo "built in $work/app/build"
