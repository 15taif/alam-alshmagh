#!/usr/bin/env bash
# Generates ios/ and android/ with `flutter create` in a temp dir and
# copies ONLY those folders in. Never overwrites lib/ or pubspec.yaml.
# Also copies data.json + images/ (repository root, the single source
# of truth) into app assets as the bundled offline catalog.
# Usage: bash scripts/generate_platforms.sh [customer|admin]
set -euo pipefail
VARIANT="${1:-customer}"

cd "$(dirname "$0")/.."          # app/
ROOT="$(cd .. && pwd)"           # repository root

mkdir -p assets/images
cp "$ROOT/data.json" assets/data.json
cp "$ROOT"/images/* assets/images/ 2>/dev/null || true
echo "Catalog assets copied from repository root."

if [ ! -d ios ] || [ ! -d android ]; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  flutter create \
    --platforms=ios,android \
    --org com.alamalshmagh \
    --project-name alam_alshmagh \
    "$TMP_DIR/app"
  cp -R "$TMP_DIR/app/ios" ./ios
  cp -R "$TMP_DIR/app/android" ./android
  echo "Generated ios/ and android/."
fi

bash scripts/set_variant.sh "$VARIANT"
