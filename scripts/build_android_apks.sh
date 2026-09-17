#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="${1:-$ROOT_DIR/dist/android}"

cd "$ROOT_DIR"

FULL_VERSION="$(awk '$1 == "version:" { print $2; exit }' pubspec.yaml)"
if [[ ! "$FULL_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?$ ]]; then
  echo "Invalid pubspec version: $FULL_VERSION" >&2
  exit 1
fi

flutter pub get
python3 scripts/prepare_android_release_plugins.py

flutter build apk \
  --release \
  --no-pub \
  --split-per-abi \
  --obfuscate \
  --split-debug-info=build/app/outputs/symbols

mkdir -p "$OUTPUT_DIR"

for mapping in \
  "app-armeabi-v7a-release.apk:v7a" \
  "app-arm64-v8a-release.apk:v8a" \
  "app-x86_64-release.apk:x64"; do
  IFS=: read -r source_file abi_suffix <<< "$mapping"
  source_path="build/app/outputs/flutter-apk/$source_file"
  destination_path="$OUTPUT_DIR/DatingApp-v${FULL_VERSION}-${abi_suffix}.apk"

  if [[ ! -f "$source_path" ]]; then
    echo "Expected APK was not produced: $source_path" >&2
    exit 1
  fi
  cp "$source_path" "$destination_path"
done

echo "Android APKs written to $OUTPUT_DIR"
