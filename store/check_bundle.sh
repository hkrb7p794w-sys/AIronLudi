#!/usr/bin/env bash
# Sucht im fertigen Android-Bundle nach Namen und Kennungen der privaten App in Texten, die Android anzeigt.
set -euo pipefail
folder=$(mktemp -d)
unzip -q "$1" 'base/manifest/*' 'base/resources.pb' 'base/res/raw/*' -d "$folder"
name=$(python3 -c 'import json; print(json.load(open("store/store.json"))["APP_NAME"])')
grep -aq "$name" "$folder/base/manifest/AndroidManifest.xml" || { echo "::error::Name fehlt im Manifest"; exit 1; }
if grep -aoE '[[:print:]]{0,40}(AIronLudi|AIronQuads|Body Battery|io\.github\.hkrb7p794w\.(gym|coach))[[:print:]]{0,40}' -r "$folder"; then
  echo "::error::Im Bundle steht noch ein alter Name"
  exit 1
fi
echo "Bundle sauber: $name"
