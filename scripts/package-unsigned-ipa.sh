#!/bin/bash
# Bouwt TruckNav zonder handtekening en stopt de app in een .ipa.
# Bedoeld voor SideStore met een gratis Apple ID.
set -euo pipefail

ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PROJECT="${XCODE_PROJECT:-TruckNav.xcodeproj}"
SCHEME="${XCODE_SCHEME:-TruckNav}"
BUNDLE_ID="${BUNDLE_ID:-nl.foxylouise.trucknav}"
DERIVED="$ROOT/build/DerivedData"
OUT="$ROOT/build/unsigned"
LOG="$OUT/xcodebuild.log"

mkdir -p "$OUT"

echo "Project:  $PROJECT"
echo "Scheme:   $SCHEME"
echo "Bundle:   $BUNDLE_ID"
xcodebuild -version

set +e
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM="" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  build >"$LOG" 2>&1
status=$?
set -e
if [ "$status" -ne 0 ]; then
  echo "xcodebuild status $status. Regels met error:" >&2
  if ! grep -n 'error:' "$LOG" >&2; then
    echo "Geen regel met error: in $LOG" >&2
    tail -n 80 "$LOG" >&2 || true
  fi
  exit "$status"
fi

APP="$(find "$DERIVED/Build/Products" -type d -name "TruckNav.app" -path "*iphoneos*" -print -quit)"
if [ -z "$APP" ]; then
  echo "Geen TruckNav.app gevonden. Zie $LOG" >&2
  exit 1
fi

rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/TruckNav.app"
rm -rf "$OUT/Payload/TruckNav.app/_CodeSignature"
# Xcode writes CFBundleName from the target name. The home screen uses these two keys.
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName FKND Navi" "$OUT/Payload/TruckNav.app/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName FKND Navi" "$OUT/Payload/TruckNav.app/Info.plist"

IPA="$OUT/TruckNav-unsigned.ipa"
rm -f "$IPA"
(
  cd "$OUT"
  zip -r -y "TruckNav-unsigned.ipa" Payload
)

unzip -l "$IPA" >"$OUT/ipa-contents.txt"
grep -q "Payload/TruckNav.app/Info.plist" "$OUT/ipa-contents.txt"
echo "IPA klaar: $IPA"
ls -lh "$IPA"
