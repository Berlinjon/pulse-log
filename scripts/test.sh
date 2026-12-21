#!/usr/bin/env bash
set -euo pipefail

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/pulselog-clang-cache}"

EXTRA_ARGS=(--disable-sandbox --enable-swift-testing --disable-xctest)

DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
if [[ "$DEV_DIR" == "/Library/Developer/CommandLineTools" ]]; then
  EXTRA_ARGS+=(
    -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks
    -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks
    -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks
    -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib
  )
fi

exec swift test "${EXTRA_ARGS[@]}" "$@"
