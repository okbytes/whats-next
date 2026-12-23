#!/bin/bash
# Assert a Release-built app is Developer ID-signed, entitled for TCC prompts, and notarizable.
# Usage: ./scripts/verify-signature.sh <path-to-.app>
set -uo pipefail

APP="${1:?usage: verify-signature.sh <path-to-.app>}"
NAME="$(basename "$APP" .app)"
EXPECTED_TEAM_ID="${EXPECTED_TEAM_ID:-P4RDBS9676}"
EXPECTED_BUNDLE_ID="${EXPECTED_BUNDLE_ID:-com.okbytes.whats-next}"
STATUS=0

# Developer ID Application certificate issued by Apple for the expected team and bundle ID.
DEV_ID_REQUIREMENT="anchor apple generic and identifier \"$EXPECTED_BUNDLE_ID\" and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$EXPECTED_TEAM_ID\""

REQUIRED_USAGE_KEYS=(
    NSCalendarsFullAccessUsageDescription
)

RESOURCE_ENTITLEMENTS=(
    NSCalendarsFullAccessUsageDescription=com.apple.security.personal-information.calendars
    NSCalendarsWriteOnlyAccessUsageDescription=com.apple.security.personal-information.calendars
)

fail() {
    echo "✗ $1" >&2
    STATUS=1
}

ENTITLEMENTS="$(mktemp)"
trap 'rm -f "$ENTITLEMENTS"' EXIT
codesign -d --entitlements - --xml "$APP" > "$ENTITLEMENTS" 2>/dev/null

INFO="$(codesign -dv --verbose=2 "$APP/Contents/MacOS/$NAME" 2>&1)"
[[ "$INFO" =~ flags=0x[0-9a-f]+\([^\)]*runtime ]] ||
    fail "$NAME: hardened runtime not enabled"
[[ "$INFO" =~ Timestamp= ]] ||
    fail "$NAME: secure timestamp missing"

codesign --verify --deep --strict -R="$DEV_ID_REQUIREMENT" "$APP" ||
    fail "$NAME.app: Developer ID signature / team ($EXPECTED_TEAM_ID) verification failed"

/usr/libexec/PlistBuddy -c "Print :com.apple.security.get-task-allow" "$ENTITLEMENTS" &>/dev/null &&
    fail "$NAME.app: get-task-allow is present (notarization requires it absent)"

for USAGE in "${REQUIRED_USAGE_KEYS[@]}"; do
    /usr/libexec/PlistBuddy -c "Print :$USAGE" "$APP/Contents/Info.plist" &>/dev/null ||
        fail "$NAME.app: required usage description $USAGE is missing from Info.plist"
done

for PAIR in "${RESOURCE_ENTITLEMENTS[@]}"; do
    USAGE="${PAIR%%=*}" ENTITLEMENT="${PAIR#*=}"
    /usr/libexec/PlistBuddy -c "Print :$USAGE" "$APP/Contents/Info.plist" &>/dev/null || continue
    [ "$(/usr/libexec/PlistBuddy -c "Print :$ENTITLEMENT" "$ENTITLEMENTS" 2>/dev/null)" = true ] ||
        fail "$NAME.app: $USAGE is declared but $ENTITLEMENT is not"
done

if [ "$STATUS" -eq 0 ]; then
    echo "✓ $NAME.app is notarizable and its prompts are entitled"
fi
exit "$STATUS"
