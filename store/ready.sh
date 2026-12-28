#!/usr/bin/env bash
# Bricht ab, solange für eine Veröffentlichung etwas fehlt, das der Code selbst prüfen kann (vor jedem Hochladen).
set -euo pipefail
python3 - <<'PY'
import json, sys, urllib.request

values = json.load(open("store/store.json", encoding="utf-8"))
missing = [key for key in ("APP_NAME", "APP_ID", "TERMS_URL", "PRIVACY_URL", "SSO_SERVER") if not str(values[key]).strip()]
if values["APP_NAME"] == "Testname":
    missing.append("APP_NAME")
if missing:
    print("::error::store/store.json: es fehlt " + ", ".join(missing))
    sys.exit(1)
try:
    request = urllib.request.Request(
        values["SSO_SERVER"].strip().rstrip("/") + "/v1/health", headers={"user-agent": "store-ready/1.0"}
    )
    with urllib.request.urlopen(request, timeout=15) as answer:
        released = json.load(answer)["maps"]["store"]
except Exception:
    print("::warning::Der Server hat nicht gemeldet, welche Kartendienste für den Store freigegeben sind.")
else:
    if released.get("route") is not True:
        print("::warning::Keine freigegebene Routenberechnung: Der Routenplaner fehlt in der Store-Ausgabe (MAPS_ROUTE_URL).")
print(f"Bereit: {values['APP_NAME']} ({values['APP_ID']})")
PY
