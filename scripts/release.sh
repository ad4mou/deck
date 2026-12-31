#!/bin/zsh
# Builds the Deck installer people can download: a universal app (Apple Silicon
# and Intel), signed with Developer ID, notarized by Apple, inside a DMG.
#
# Usage: scripts/release.sh      → build/release/Deck.dmg
#
# Apple can take minutes or hours. If this is interrupted while waiting, run it
# again: it picks up the same submission instead of sending a new one. If the code
# has changed since, that submission is no use, so it builds and sends a new one.
#
# Only the maintainer needs this. It requires a "Developer ID Application"
# certificate and a saved notarization login:
#   xcrun notarytool store-credentials "mac-apps" --team-id TEAM --apple-id EMAIL
# Override the login's name with NOTARY_PROFILE="…".
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-mac-apps}"
OUT=build/release
APP="$OUT/dmg/Deck.app"
DMG="$OUT/Deck.dmg"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 'Developer ID Application' | sed -E 's/.*"(.*)"/\1/' || true)}"
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate found." >&2; exit 1; }

# Sends a file to Apple once, remembering the submission's ID in a file.
submit() {
  local result id
  result="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --output-format json)"
  id="$(plutil -extract id raw - <<<"$result")"
  echo "$id" > "$2"
  echo "Sent $1 to Apple ($id)"
}

# Waits for a submission and fails unless Apple accepts it.
await() {
  local id state
  id="$(<"$1")"
  xcrun notarytool wait "$id" --keychain-profile "$PROFILE" >/dev/null || true
  state="$(xcrun notarytool info "$id" --keychain-profile "$PROFILE" --output-format json | plutil -extract status raw -)"
  echo "Apple: $state ($id)"
  case "$state" in
    Accepted) ;;
    "In Progress") echo "Not finished yet. Run this again to keep waiting." >&2; exit 2 ;;
    *) xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2; rm "$1"; exit 1 ;;
  esac
}

# What a submission was built from. IDs from any other code are never reused.
FINGERPRINT="$(find Sources Resources Package.swift -type f ! -name .DS_Store -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1)"
if [[ -f "$OUT/app.id" && "$(cat "$OUT/source.sha256" 2>/dev/null)" != "$FINGERPRINT" ]]; then
  echo "The code has changed since the last submission, so this is a new build."
  rm -f "$OUT/app.id" "$OUT/dmg.id"
fi

if [[ ! -f "$OUT/app.id" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Deck"

  rm -rf "$OUT"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$BIN" "$APP/Contents/MacOS/Deck"
  strip -S "$APP/Contents/MacOS/Deck"   # drops debug info, including local file paths
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  cp Resources/AppIcon.icns "$APP/Contents/Resources/"
  # No entitlements: Deck needs none. It has no helpers or frameworks to sign first.
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
  codesign --verify --strict "$APP"

  ditto -c -k --keepParent "$APP" "$OUT/Deck.zip"
  echo "$FINGERPRINT" > "$OUT/source.sha256"
  submit "$OUT/Deck.zip" "$OUT/app.id"
fi

if [[ ! -f "$OUT/dmg.id" ]]; then
  # Approve the app itself first, so it also opens offline once copied out.
  await "$OUT/app.id"
  xcrun stapler staple -q "$APP"

  rm -f "$DMG"
  ln -sfn /Applications "$OUT/dmg/Applications"
  hdiutil create -quiet -volname Deck -srcfolder "$OUT/dmg" -format UDZO "$DMG"
  codesign --timestamp --sign "$IDENTITY" "$DMG"
  submit "$DMG" "$OUT/dmg.id"
fi

await "$OUT/dmg.id"
xcrun stapler staple -q "$DMG"

spctl --assess --type open --context context:primary-signature -v "$DMG"
rm -rf "$OUT/dmg" "$OUT/Deck.zip" "$OUT/app.id" "$OUT/dmg.id" "$OUT/source.sha256"
echo "Ready: $DMG"
