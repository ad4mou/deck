#!/bin/zsh
# Builds Deck.app into ./build and signs it.
#
# Usage: scripts/build-app.sh [debug|release] [install]   (default: release)
#
# "install" also copies the app to /Applications (needed for start at login).
# A debug build is "Deck Debug.app", with its own bundle ID and settings.
#
# Signing uses your "Apple Development" certificate if you have one. Override
# with SIGN_IDENTITY="…" or SIGN_IDENTITY="-" for ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

# Your own settings (not in git): e.g. BUNDLE_ID=com.yourname.deck
[[ -f scripts/local.env ]] && source scripts/local.env
BUNDLE_ID="${BUNDLE_ID:-app.deck.dock}"

CONFIG=release
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    debug|release) CONFIG="$arg" ;;
    install) INSTALL=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
NAME=Deck
if [[ "$CONFIG" == debug ]]; then
  NAME="Deck Debug"; BUNDLE_ID="$BUNDLE_ID.debug"
  (( INSTALL )) && { echo "Only release builds can be installed" >&2; exit 1; }
fi
APP="build/$NAME.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Deck"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Deck"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" -c "Set :CFBundleDisplayName $NAME" "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 'Apple Development' | sed -E 's/.*"(.*)"/\1/' || true)}"
IDENTITY="${IDENTITY:--}"
codesign --force --options runtime --sign "$IDENTITY" "$APP"
echo "Built $APP (signed with: $IDENTITY)"

if (( INSTALL )); then
  DEST=/Applications/Deck.app
  # Without admin rights: update a copy you own, or use your own Applications folder.
  [[ -w /Applications || -w "$DEST" ]] || DEST="$HOME/Applications/Deck.app"
  mkdir -p "$DEST"
  if pgrep -f "$DEST/Contents/MacOS/Deck" >/dev/null; then pkill -f "$DEST/Contents/MacOS/Deck" || true; sleep 1; fi
  rm -rf "$DEST/Contents"
  ditto "$APP" "$DEST"
  "$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true
  "$LSREGISTER" -f "$DEST"
  echo "Installed $DEST"
fi
