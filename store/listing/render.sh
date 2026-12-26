#!/usr/bin/env bash
# Bilder für beide Stores aus der echten App mit Demodaten, deutsch und englisch, nach build/store-bilder.
# Aufruf im Projektordner; braucht Flutter und Playwright. NAME steht auf der Titelgrafik von Google Play.
set -euo pipefail
cd "$(dirname "$0")/../.."
shots=$(node store/listing/screenshots.mjs --names)
for english in false true; do
  flutter test --tags screenshots --update-goldens --plain-name "store-" \
    --dart-define=SCREENSHOTS=true --dart-define=LISTING=true --dart-define=EDITION=store \
    --dart-define=ENGLISH="$english" --dart-define=SHOTS="$shots" test/screenshots
done
node store/listing/screenshots.mjs
