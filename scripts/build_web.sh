#!/usr/bin/env bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$APP_ROOT"
flutter build web --release "$@"
python3 scripts/prepare_offline_web.py build/web
