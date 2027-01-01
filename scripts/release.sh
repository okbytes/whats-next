#!/bin/bash
# Build, verify, notarize, staple, re-verify, tag, and publish a What's Next release.
# Usage: ./scripts/release.sh [version]
#
# With no version it bumps the latest GitHub release's minor (e.g. v0.1.0 -> 0.2.0).
# Needs a Developer ID Application certificate and an App Store Connect Team API key in
# ~/.config/apple-notary/config (or NOTARY_KEY / NOTARY_KEY_ID / NOTARY_ISSUER; optional
# NOTARY_PROFILE overrides with a keychain profile).
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
REPO="okbytes/whats-next"
NOTARY_CONFIG="${NOTARY_CONFIG:-$HOME/.config/apple-notary/config}"
NOTARY_AUTH=()
NOTARY_DESC=""
NOTARY_ERROR=""
DERIVED="build/ReleaseDerivedData.noindex"
APP_NAME="What's Next.app"
BUNDLE_ID="com.okbytes.whats-next"
EXPECTED_TEAM_ID="${EXPECTED_TEAM_ID:-P4RDBS9676}"
DEV_ID_REQUIREMENT="anchor apple generic and identifier \"$BUNDLE_ID\" and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$EXPECTED_TEAM_ID\""
APP="$DERIVED/Build/Products/Release/$APP_NAME"
WORK_DIR=""

cleanup() {
    [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"
}
trap cleanup EXIT

fail() {
    echo "✗ $1" >&2
    exit 1
}

trim_ws() {
    local v="$1"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    printf '%s' "$v"
}

# Read an API key directly so notarization never touches Keychain when the screen is locked.
load_notary_auth() {
    local profile="${NOTARY_PROFILE:-}"
    local key="${NOTARY_KEY:-}"
    local key_id="${NOTARY_KEY_ID:-}"
    local issuer="${NOTARY_ISSUER:-}"
    local key_from_config=0
    local config_dir
    config_dir="$(dirname "$NOTARY_CONFIG")"

    NOTARY_AUTH=()
    NOTARY_DESC=""
    NOTARY_ERROR=""

    if [ -n "$profile" ]; then
        NOTARY_AUTH=(--keychain-profile "$profile")
        NOTARY_DESC="keychain profile '$profile'"
        return 0
    fi

    if [ -e "$NOTARY_CONFIG" ]; then
        if [ ! -f "$NOTARY_CONFIG" ] || [ ! -r "$NOTARY_CONFIG" ]; then
            NOTARY_ERROR="Notary config is not readable: $NOTARY_CONFIG"
            return 2
        fi
        local line k v
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            line="$(trim_ws "$line")"
            [ -n "$line" ] || continue
            case "$line" in
                \#*) continue ;;
                export[[:space:]]*) line="$(trim_ws "${line#export}")" ;;
            esac
            case "$line" in
                *=*) ;;
                *) continue ;;
            esac
            k="$(trim_ws "${line%%=*}")"
            v="$(trim_ws "${line#*=}")"
            case "$v" in
                \"*\")
                    if [ "${#v}" -ge 2 ]; then
                        v="${v#\"}"
                        v="${v%\"}"
                    fi
                    ;;
                \'*\')
                    if [ "${#v}" -ge 2 ]; then
                        v="${v#\'}"
                        v="${v%\'}"
                    fi
                    ;;
            esac
            case "$k" in
                NOTARY_KEY)
                    if [ -z "$key" ] && [ -n "$v" ]; then
                        key="$v"
                        key_from_config=1
                    fi
                    ;;
                NOTARY_KEY_ID) [ -n "$key_id" ] || key_id="$v" ;;
                NOTARY_ISSUER) [ -n "$issuer" ] || issuer="$v" ;;
            esac
        done < "$NOTARY_CONFIG"
    fi

    if [ -z "$key" ] && [ -n "$key_id" ]; then
        if [ -f "$config_dir/AuthKey_${key_id}.p8" ]; then
            key="$config_dir/AuthKey_${key_id}.p8"
        elif [ -f "$config_dir/AuthKey.p8" ]; then
            key="$config_dir/AuthKey.p8"
        fi
    fi

    if [ -n "$key" ]; then
        case "$key" in
            "~/"*) key="$HOME/${key:2}" ;;
            /*) ;;
            *)
                if [ "$key_from_config" -eq 1 ]; then
                    key="$config_dir/$key"
                fi
                ;;
        esac
    fi

    if [ -z "$key" ] && [ -z "$key_id" ] && [ -z "$issuer" ]; then
        NOTARY_ERROR="No notary API key configured (create $NOTARY_CONFIG with NOTARY_KEY_ID and NOTARY_ISSUER, plus AuthKey_<KEY_ID>.p8, or set NOTARY_KEY / NOTARY_KEY_ID / NOTARY_ISSUER)."
        return 1
    fi
    if [ -z "$key_id" ]; then
        NOTARY_ERROR="NOTARY_KEY_ID is not set (check $NOTARY_CONFIG or environment)."
        return 2
    fi
    if [ -z "$issuer" ]; then
        NOTARY_ERROR="NOTARY_ISSUER is not set (use an App Store Connect Team API key; check $NOTARY_CONFIG or environment)."
        return 2
    fi
    if [ -z "$key" ]; then
        NOTARY_ERROR="No AuthKey_${key_id}.p8 found in $config_dir (place the .p8 there or set NOTARY_KEY)."
        return 2
    fi
    if [ ! -f "$key" ] || [ ! -r "$key" ] || [ ! -s "$key" ]; then
        NOTARY_ERROR="Notary API key file is missing or unreadable: $key"
        return 2
    fi
    if ! grep -q -- '-----BEGIN PRIVATE KEY-----' "$key"; then
        NOTARY_ERROR="Notary API key is not a PEM .p8 private key: $key"
        return 2
    fi

    NOTARY_AUTH=(--key "$key" --key-id "$key_id" --issuer "$issuer")
    NOTARY_DESC="API key $key_id"
    return 0
}

command -v xcodegen >/dev/null || fail "xcodegen not found (brew install xcodegen)."
command -v gh >/dev/null || fail "Install the GitHub CLI (brew install gh), then run: gh auth login"

load_notary_auth || fail "$NOTARY_ERROR"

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

if ! notary_err="$(xcrun notarytool history "${NOTARY_AUTH[@]}" 2>&1 >/dev/null)"; then
    fail "Notary authentication failed ($NOTARY_DESC): $(grep -m1 . <<<"$notary_err" || echo "notarytool failed.")"
fi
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
WORK_DIR="$(mktemp -d)"
build_args=(
    -project WhatsNext.xcodeproj -scheme WhatsNext -configuration Release
    -derivedDataPath "$DERIVED" -quiet
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER"
)
if security find-identity -p codesigning -v | grep -F '"Developer ID Application:' | grep -F "($EXPECTED_TEAM_ID)" >/dev/null; then
    xcodebuild "${build_args[@]}" -destination platform=macOS clean build
else
    echo "▸ Using Xcode cloud-managed Developer ID signing…"
    # Xcode signs the archive for development, then signs the exported app for distribution.
    archive="$WORK_DIR/WhatsNext.xcarchive"
    options="$WORK_DIR/ExportOptions.plist"
    plutil -create xml1 "$options"
    plutil -insert method -string developer-id "$options"
    plutil -insert teamID -string "$EXPECTED_TEAM_ID" "$options"
    plutil -insert signingStyle -string automatic "$options"
    plutil -insert manageAppVersionAndBuildNumber -bool false "$options"
    xcodebuild "${build_args[@]}" -destination 'generic/platform=macOS' -archivePath "$archive" \
        CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" OTHER_CODE_SIGN_FLAGS="" clean archive
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$WORK_DIR/export" \
        -exportOptionsPlist "$options" -allowProvisioningUpdates
    APP="$WORK_DIR/export/$APP_NAME"
fi
./scripts/verify-signature.sh "$APP"

echo "▸ Notarizing ($NOTARY_DESC)…"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
result="$(xcrun notarytool submit "$ZIP" "${NOTARY_AUTH[@]}" --wait --output-format json || true)"
status="$(plutil -extract status raw -o - - <<<"$result" 2>/dev/null || true)"
if [ "$status" != "Accepted" ]; then
    id="$(plutil -extract id raw -o - - <<<"$result" 2>/dev/null || true)"
    if [ -n "$id" ]; then
        xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" >&2 || true
    fi
    fail "Notarization was not accepted${status:+ ($status)}."
fi
xcrun stapler staple -q "$APP"
# Re-zipped after stapling so the published archive opens offline.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "▸ Verifying shipped archive…"
ditto -x -k "$ZIP" "$WORK_DIR"
SHIPPED="$WORK_DIR/$APP_NAME"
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
