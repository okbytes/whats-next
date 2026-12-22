#!/bin/bash
# Generate project (if needed), build What's Next Dev, and install into ~/Applications.
set -euo pipefail

cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DERIVED="build/DevDerivedData.noindex"
APP_NAME="What's Next Dev.app"
DEST="$HOME/Applications/$APP_NAME"
BUNDLE_ID="com.okbytes.whats-next.dev"

if [ ! -d "WhatsNext.xcodeproj" ]; then
    command -v xcodegen >/dev/null || {
        echo "✗ xcodegen not found (brew install xcodegen)" >&2
        exit 1
    }
    echo "▸ Generating WhatsNext.xcodeproj…"
    xcodegen generate
fi

echo "▸ Building ${APP_NAME}…"
xcodebuild -project WhatsNext.xcodeproj -scheme WhatsNext -configuration Debug \
    -derivedDataPath "$DERIVED" -destination platform=macOS \
    build -quiet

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
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$DERIVED/Build/Products/Debug/$APP_NAME" "$DEST"
open "$DEST"
echo "✓ ${APP_NAME} is running"
