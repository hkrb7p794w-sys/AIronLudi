#!/usr/bin/env bash
set -euo pipefail

repo="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
version="$(sed -n 's/^ *FLUTTER_VERSION: *"\(.*\)"/\1/p' "$repo/.github/workflows/flutter.yml" | head -1)"
target="${FLUTTER_HOME:-$HOME/flutter-$version}"

if [ -z "$version" ]; then
  echo "FLUTTER_VERSION fehlt in .github/workflows/flutter.yml" >&2
  exit 1
fi

installed() {
  command -v flutter >/dev/null && [[ "$(flutter --version 2>/dev/null)" == *"Flutter $version "* ]]
}

if ! installed; then
  if [ "$(uname -s)" != "Linux" ] || [ "$(uname -m)" != "x86_64" ] || [ ! -w /usr/local/bin ]; then
    echo "Bitte Flutter $version installieren und in den PATH aufnehmen." >&2
    exit 1
  fi
  if [ ! -x "$target/bin/flutter" ]; then
    releases="https://storage.googleapis.com/flutter_infra_release/releases"
    entry="$(curl -fsSL "$releases/releases_linux.json" | VERSION="$version" node -e '
      const { releases } = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
      const hit = releases.find((r) => r.version === process.env.VERSION && r.channel === "stable");
      if (!hit) process.exit(1);
      console.log(hit.archive, hit.sha256);
    ')"
    read -r archive sha <<<"$entry"
    download="$(mktemp -d)"
    trap 'rm -rf "$download"' EXIT
    curl -fsSL "$releases/$archive" -o "$download/flutter.tar.xz"
    echo "$sha  $download/flutter.tar.xz" | sha256sum -c - >/dev/null
    tar -xJf "$download/flutter.tar.xz" -C "$download" --no-same-owner
    mkdir -p "$(dirname "$target")"
    mv "$download/flutter" "$target"
  fi
  git config --global --get-all safe.directory | grep -qxF "$target" || git config --global --add safe.directory "$target"
  ln -sf "$target/bin/flutter" /usr/local/bin/flutter
  ln -sf "$target/bin/dart" /usr/local/bin/dart
fi

cd "$repo"
worker=""
if [ ! -d worker/node_modules ]; then
  (cd worker && npm ci --silent) &
  worker=$!
fi
flutter pub get >/dev/null
(cd packages/coach_core && dart pub get >/dev/null)
[ -z "$worker" ] || wait "$worker"
echo "Bereit: Flutter $version, Node $(node -v)"
