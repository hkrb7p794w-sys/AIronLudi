#!/usr/bin/env bash
# Für GitHub Actions: Pakete holen, bei fehlendem Namen einen Testnamen setzen, dann Name und Symbol eintragen.
set -euo pipefail
flutter pub get
python3 - <<'PY'
import json

path = "store/store.json"
values = json.load(open(path, encoding="utf-8"))
if not values["APP_NAME"].strip():
    print("::warning::store/store.json hat noch keinen Namen – Build nur zum Prüfen")
    values["APP_NAME"] = "Testname"
    json.dump(values, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
for key in ("TERMS_URL", "PRIVACY_URL"):
    if not values[key]:
        print(f"::warning::{key} fehlt in store/store.json – so nicht einreichen")
PY
dart run tool/store_build.dart
