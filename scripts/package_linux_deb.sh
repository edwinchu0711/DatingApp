#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -ge 1 ]]; then
  FULL_VERSION="$1"
else
  FULL_VERSION="$(awk '$1 == "version:" { print $2; exit }' "$ROOT_DIR/pubspec.yaml")"
fi
OUTPUT_DIR="${2:-$ROOT_DIR/dist/linux}"

if [[ ! "$FULL_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?$ ]]; then
  echo "Invalid package version: $FULL_VERSION" >&2
  exit 1
fi

BUNDLE_DIR="$ROOT_DIR/build/linux/x64/release/bundle"
if [[ ! -d "$BUNDLE_DIR" ]]; then
  echo "Flutter Linux bundle was not found: $BUNDLE_DIR" >&2
  exit 1
fi

if [[ ! -f "$ROOT_DIR/web/icons/Icon-512.png" ]]; then
  echo "Linux package icon was not found: $ROOT_DIR/web/icons/Icon-512.png" >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"
PACKAGE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dating-app-deb.XXXXXX")"
trap 'rm -rf "$PACKAGE_ROOT"' EXIT

mkdir -p \
  "$PACKAGE_ROOT/DEBIAN" \
  "$PACKAGE_ROOT/opt/dating-app" \
  "$PACKAGE_ROOT/usr/bin" \
  "$PACKAGE_ROOT/usr/share/applications" \
  "$PACKAGE_ROOT/usr/share/icons/hicolor/512x512/apps"

cp -a "$BUNDLE_DIR/." "$PACKAGE_ROOT/opt/dating-app/"

cat > "$PACKAGE_ROOT/DEBIAN/control" <<EOF
Package: dating-app
Version: $FULL_VERSION
Section: net
Priority: optional
Architecture: amd64
Maintainer: DatingApp Maintainers
Depends: libc6, libgcc-s1, libstdc++6, libgtk-3-0t64 | libgtk-3-0, libwebkit2gtk-4.1-0, libblkid1, liblzma5
Description: DatingApp desktop client
 A Flutter desktop client for the DatingApp service.
EOF

cat > "$PACKAGE_ROOT/usr/bin/dating-app" <<'EOF'
#!/bin/sh
exec /opt/dating-app/dating_app "$@"
EOF

cat > "$PACKAGE_ROOT/usr/share/applications/dating-app.desktop" <<'EOF'
[Desktop Entry]
Name=DatingApp
Comment=DatingApp desktop client
Exec=dating-app %U
Icon=dating-app
Terminal=false
Type=Application
Categories=Network;InstantMessaging;
StartupWMClass=dating_app
EOF

cp "$ROOT_DIR/web/icons/Icon-512.png" \
  "$PACKAGE_ROOT/usr/share/icons/hicolor/512x512/apps/dating-app.png"

chmod 0755 "$PACKAGE_ROOT/usr/bin/dating-app"
chmod 0644 \
  "$PACKAGE_ROOT/DEBIAN/control" \
  "$PACKAGE_ROOT/usr/share/applications/dating-app.desktop" \
  "$PACKAGE_ROOT/usr/share/icons/hicolor/512x512/apps/dating-app.png"

PACKAGE_PATH="$OUTPUT_DIR/DatingApp-v${FULL_VERSION}-Linux-amd64.deb"
dpkg-deb --build --root-owner-group "$PACKAGE_ROOT" "$PACKAGE_PATH" >/dev/null
dpkg-deb --info "$PACKAGE_PATH"

echo "Linux package written to $PACKAGE_PATH"
