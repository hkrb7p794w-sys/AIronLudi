#!/usr/bin/env bash
# Bricht ab, solange für eine Veröffentlichung etwas fehlt, das der Code selbst prüfen kann (vor jedem Hochladen).
set -euo pipefail
python3 - <<'PY'
import json, sys

values = json.load(open("store/store.json", encoding="utf-8"))
missing = [key for key in ("APP_NAME", "APP_ID", "TERMS_URL", "PRIVACY_URL", "SSO_SERVER") if not str(values[key]).strip()]
if values["APP_NAME"] == "Testname":
    missing.append("APP_NAME")
if missing:
    print("::error::store/store.json: es fehlt " + ", ".join(missing))
    sys.exit(1)
print(f"Bereit: {values['APP_NAME']} ({values['APP_ID']})")
PY
