#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_BIN="$(mktemp /tmp/monolist-motto-smoke.XXXXXX)"
MODULE_CACHE="/tmp/monolist-module-cache"
mkdir -p "$MODULE_CACHE"
trap 'rm -f "$TMP_BIN"' EXIT

SDK_ARGS=()
if [[ -n "${MONOLIST_SDK:-}" ]]; then
  SDK_ARGS=(-sdk "$MONOLIST_SDK")
elif [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SDK_ARGS=(-sdk "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
fi

swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "${SDK_ARGS[@]}" \
  -target arm64-apple-macosx14.0 \
  "$ROOT_DIR/MonoList/Shared/AtomicFileWriter.swift" \
  "$ROOT_DIR/MonoList/Motto/DesktopMottoModels.swift" \
  "$ROOT_DIR/MonoList/Motto/DesktopMottoStore.swift" \
  "$ROOT_DIR/Tests/DesktopMottoSmoke.swift" \
  -o "$TMP_BIN"

TMPDIR=/tmp "$TMP_BIN"
