#!/bin/bash
# Generate the Xcode project, build a team-signed What's Next Dev, verify it, and install into /Applications.
set -euo pipefail

cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DERIVED="build/DevDerivedData.noindex"
APP_NAME="What's Next Dev.app"
# Set APPLICATIONS_DIR to install elsewhere. A copy already in ~/Applications is updated in place.
if [ -z "${APPLICATIONS_DIR:-}" ]; then
    APPLICATIONS_DIR="/Applications"
    if [ ! -e "/Applications/$APP_NAME" ] && [ -e "$HOME/Applications/$APP_NAME" ]; then
        APPLICATIONS_DIR="$HOME/Applications"
    fi
fi
DEST="$APPLICATIONS_DIR/$APP_NAME"
BUNDLE_ID="com.okbytes.whats-next.dev"

fail() {
    echo "✗ $1" >&2
    exit 1
}

command -v xcodegen >/dev/null || fail "xcodegen not found (brew install xcodegen)"
security find-identity -p codesigning -v | grep -q '"Apple Development' ||
    fail "No Apple Development certificate — sign in to Xcode (Settings ▸ Accounts)."

echo "▸ Generating WhatsNext.xcodeproj…"
xcodegen generate >/dev/null

echo "▸ Building ${APP_NAME}…"
xcodebuild -project WhatsNext.xcodeproj -scheme WhatsNext -configuration Debug \
    -derivedDataPath "$DERIVED" -destination platform=macOS \
    build -quiet

BUILT_APP="$DERIVED/Build/Products/Debug/$APP_NAME"
codesign --verify --deep --strict "$BUILT_APP" || fail "Built app failed signature verification."

mkdir -p "$APPLICATIONS_DIR"
STAGING="$(mktemp -d "$APPLICATIONS_DIR/.whats-next-dev.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
ditto "$BUILT_APP" "$STAGING/$APP_NAME"
codesign --verify --deep --strict "$STAGING/$APP_NAME" || fail "Staged app failed signature verification."

if pgrep -qf "$DEST/Contents/MacOS/"; then
    echo "▸ Quitting running copy…"
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    for _ in $(seq 1 50); do
        pgrep -qf "$DEST/Contents/MacOS/" || break
        sleep 0.1
    done
    pkill -f "$DEST/Contents/MacOS/" 2>/dev/null || true
fi

echo "▸ Installing ${DEST}"
rm -rf "$DEST"
mv "$STAGING/$APP_NAME" "$DEST"
open "$DEST"
echo "✓ ${APP_NAME} ($(git rev-parse --short HEAD 2>/dev/null || echo local)) is running"
