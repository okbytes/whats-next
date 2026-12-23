#!/bin/bash
# Build, verify, notarize, staple, re-verify, tag, and publish a What's Next release.
# Usage: ./scripts/release.sh [version]
#
# With no version it bumps the latest GitHub release's minor (e.g. v0.1.0 -> 0.2.0).
# Needs a Developer ID Application certificate and a notarytool keychain profile
# (default: NOTARY_PROFILE=whats-next; override with NOTARY_PROFILE=<profile>).
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
REPO="okbytes/whats-next"
PROFILE="${NOTARY_PROFILE:-}"
DERIVED="build/ReleaseDerivedData.noindex"
APP_NAME="What's Next.app"
BUNDLE_ID="com.okbytes.whats-next"
EXPECTED_TEAM_ID="${EXPECTED_TEAM_ID:-P4RDBS9676}"
DEV_ID_REQUIREMENT="anchor apple generic and identifier \"$BUNDLE_ID\" and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$EXPECTED_TEAM_ID\""
APP="$DERIVED/Build/Products/Release/$APP_NAME"
CHECK=""

cleanup() {
    [ -n "$CHECK" ] && rm -rf "$CHECK"
}
trap cleanup EXIT

fail() {
    echo "✗ $1" >&2
    exit 1
}

command -v xcodegen >/dev/null || fail "xcodegen not found (brew install xcodegen)."
command -v gh >/dev/null || fail "Install the GitHub CLI (brew install gh), then run: gh auth login"

if [ -z "$PROFILE" ]; then
    for candidate in whats-next tinycast netnewslist-notary; do
        if xcrun notarytool history --keychain-profile "$candidate" >/dev/null 2>&1; then
            PROFILE="$candidate"
            break
        fi
    done
fi
[ -n "$PROFILE" ] ||
    fail "No notarytool profile found (run: xcrun notarytool store-credentials whats-next --apple-id <id> --team-id $EXPECTED_TEAM_ID)."

git fetch -q --tags origin

latest="$(gh release view --repo "$REPO" --json tagName -q .tagName 2>/dev/null || echo none)"
if [ $# -gt 0 ]; then
    VERSION="$1"
elif [[ "$latest" =~ ^v([0-9]+)\.([0-9]+)\.[0-9]+$ ]]; then
    VERSION="${BASH_REMATCH[1]}.$((BASH_REMATCH[2] + 1)).0"
else
    fail "No release to bump from (latest: $latest); pass a version: release.sh <version>"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Version must look like 0.1.0."
TAG="v$VERSION"
ZIP="build/WhatsNext-$VERSION.zip"

security find-identity -p codesigning -v | grep -q '"Developer ID Application' ||
    fail "No Developer ID Application certificate in the keychain."
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 ||
    fail "No notarytool profile named '$PROFILE' (run: xcrun notarytool store-credentials $PROFILE --apple-id <id> --team-id $EXPECTED_TEAM_ID)."
[ -z "$(git status --porcelain)" ] || fail "Commit or discard local changes first."
! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 || fail "Release $TAG already exists."

COMMIT="$(git rev-parse HEAD)"
BUILD_NUMBER="$(git rev-list --count "$COMMIT")"

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    TAG_COMMIT="$(git rev-list -n 1 "$TAG")"
    [ "$TAG_COMMIT" = "$COMMIT" ] ||
        fail "$TAG already exists on $TAG_COMMIT (HEAD is $COMMIT); pass another version."
    echo "▸ Resuming unpublished tag $TAG on $(git rev-parse --short "$COMMIT")…"
fi

# Generate release notes before creating or pushing any tag so failures stop early.
if [ "$latest" = none ] || ! git rev-parse -q --verify "refs/tags/$latest" >/dev/null; then
    NOTES="Release $VERSION of What's Next."
else
    NOTES="$(git log --format='- %s' "$latest..$COMMIT")"
    [ -n "$NOTES" ] || NOTES="Release $VERSION of What's Next."
fi

echo "▸ Running model tests…"
./scripts/run-tests.sh

echo "▸ Generating WhatsNext.xcodeproj…"
xcodegen generate >/dev/null

echo "▸ Building What's Next $VERSION ($(git rev-parse --short "$COMMIT"))…"
xcodebuild -project WhatsNext.xcodeproj -scheme WhatsNext -configuration Release \
    -derivedDataPath "$DERIVED" -destination platform=macOS \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    clean build -quiet
./scripts/verify-signature.sh "$APP"

echo "▸ Notarizing…"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
result="$(xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait --output-format json)"
if [ "$(plutil -extract status raw -o - - <<<"$result")" != "Accepted" ]; then
    id="$(plutil -extract id raw -o - - <<<"$result" 2>/dev/null || true)"
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
    fail "Notarization was not accepted."
fi
xcrun stapler staple -q "$APP"
# Re-zipped after stapling so the published archive opens offline.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "▸ Verifying shipped archive…"
CHECK="$(mktemp -d)"
ditto -x -k "$ZIP" "$CHECK"
SHIPPED="$CHECK/$APP_NAME"
[ "$(plutil -extract CFBundleIdentifier raw "$SHIPPED/Contents/Info.plist")" = "$BUNDLE_ID" ] ||
    fail "Shipped bundle ID mismatch."
[ "$(plutil -extract CFBundleShortVersionString raw "$SHIPPED/Contents/Info.plist")" = "$VERSION" ] ||
    fail "Shipped version mismatch."
codesign --verify --deep --strict -R="$DEV_ID_REQUIREMENT" "$SHIPPED" ||
    fail "Shipped app Developer ID signature / team verification failed."
xcrun stapler validate -q "$SHIPPED" || fail "Shipped app stapler ticket failed."
spctl --assess --type execute "$SHIPPED" || fail "Gatekeeper rejected the shipped app."

echo "▸ Publishing ${TAG}…"
if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    git tag -a "$TAG" "$COMMIT" -m "What's Next $VERSION"
fi
git push -q origin "$TAG"
gh release create "$TAG" "$ZIP" --repo "$REPO" --verify-tag \
    --title "What's Next $VERSION" --notes "$NOTES" --latest
echo "✓ What's Next $VERSION is released; ./scripts/install.sh installs it"
