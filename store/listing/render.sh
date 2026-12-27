#!/usr/bin/env bash
# Bilder für beide Stores aus der echten App mit Demodaten, deutsch, englisch und amerikanisch (Meilen, Pfund), nach build/store-bilder.
# Aufruf im Projektordner; braucht Flutter und Playwright. NAME steht auf der Titelgrafik von Google Play.
set -euo pipefail
cd "$(dirname "$0")/../.."
shots=$(node store/listing/screenshots.mjs --names)
for language in de en us; do
  english=$([ "$language" = de ] && echo false || echo true)
  us=$([ "$language" = us ] && echo true || echo false)
  flutter test --tags screenshots --update-goldens --plain-name "store-" \
    --dart-define=SCREENSHOTS=true --dart-define=LISTING=true --dart-define=EDITION=store \
    --dart-define=ENGLISH="$english" --dart-define=US="$us" --dart-define=SHOTS="$shots" test/screenshots
done
node store/listing/screenshots.mjs
