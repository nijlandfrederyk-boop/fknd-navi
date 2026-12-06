#!/bin/bash
# Boots an iPhone simulator, launches TruckNav with demo data, and saves PNGs.
# No TomTom key is used.
set -euo pipefail

ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUNDLE="${BUNDLE_ID:-nl.foxylouise.trucknav}"
DERIVED="$ROOT/build/SimDerived"
OUT="$ROOT/build/screenshots"
mkdir -p "$OUT"

UDID="$(python3 - << 'PY'
import json, subprocess
raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
data = json.loads(raw)
phones = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        name = device.get("name", "")
        if device.get("isAvailable") and name.startswith("iPhone"):
            phones.append((runtime, name, device["udid"]))
preferred = ("iPhone 16", "iPhone 17", "iPhone 15", "iPhone 14")
for want in preferred:
    for runtime, name, udid in phones:
        if name == want or name.startswith(want + " "):
            print(udid)
            raise SystemExit
if not phones:
    raise SystemExit("no iPhone simulator")
print(phones[-1][2])
PY
)"

echo "Simulator: $UDID"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b

echo "Building for simulator"
xcodebuild \
  -project TruckNav.xcodeproj \
  -scheme TruckNav \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "id=$UDID" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM="" \
  build

APP="$(find "$DERIVED/Build/Products" -type d -name "TruckNav.app" -path "*iphonesimulator*" -print -quit)"
if [ -z "$APP" ]; then
  echo "Geen simulator-app gevonden" >&2
  exit 1
fi

xcrun simctl install "$UDID" "$APP"

capture() {
  local name="$1"
  local screen="$2"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  local container
  container="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null || true)"
  if [ -n "$container" ]; then
    rm -f "$container/Documents/screenshot-ready.txt"
  fi
  xcrun simctl launch "$UDID" "$BUNDLE" -uiScreenshots -screenshotScreen "$screen" >/dev/null
  local ready=""
  for _ in $(seq 1 150); do
    container="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null || true)"
    if [ -n "$container" ] && [ -f "$container/Documents/screenshot-ready.txt" ]; then
      ready=1
      break
    fi
    sleep 1
  done
  if [ -z "$ready" ]; then
    echo "Geen klaar-signaal voor $name" >&2
    xcrun simctl io "$UDID" screenshot "$OUT/${name}-timeout.png" || true
    exit 1
  fi
  rm -f "$container/Documents/screenshot-ready.txt"
  sleep 0.4
  xcrun simctl io "$UDID" screenshot "$OUT/${name}.png"
  echo "Vastgelegd: $OUT/${name}.png"
}

capture trucknav-start start
capture trucknav-kaart kaart
capture trucknav-keuze keuze
# Top-down fit of every alternative, with follow paused.
capture trucknav-overzicht overzicht
capture trucknav-navigatie navigatie
capture trucknav-navigatie-licht navigatie-dag
capture trucknav-suggesties suggesties
capture trucknav-recenten recenten
capture trucknav-voertuig voertuig
capture trucknav-rusttijden rusttijden
capture trucknav-parkings parkings
capture trucknav-instellingen instellingen

echo "Screenshots klaar in $OUT"
ls -lh "$OUT"
