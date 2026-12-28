#!/bin/zsh
# Builds the files of a release into dist/: a signed and notarized DMG, a ZIP and their checksums.
# GitHub Actions runs this for every v* tag. It does not publish anything itself.
#
# Usage: scripts/release.sh [--skip-notarization]
#
# --skip-notarization signs and packages only, for trying the script locally. Never publish the result.
#
# Environment:
#   VERSION            required, for example 1.0.0
#   SIGN_IDENTITY      default: the first "Developer ID Application" identity in the keychain
#   NOTARY_KEY_FILE    App Store Connect team key (.p8), with NOTARY_KEY_ID and NOTARY_ISSUER_ID
set -euo pipefail
cd "${0:A:h}/.."

fail() { echo "error: $*" >&2; exit 1 }

NOTARIZE=true
[[ "${1:-}" == "--skip-notarization" ]] && NOTARIZE=false
[[ "${VERSION:-}" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "set VERSION, for example VERSION=1.0.0"
if $NOTARIZE; then
    [[ -f "${NOTARY_KEY_FILE:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]] \
        || fail "set NOTARY_KEY_FILE, NOTARY_KEY_ID and NOTARY_ISSUER_ID"
    NOTARY_ARGUMENTS=(--key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
fi
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    # The hash, not the name: during a renewal two certificates have the same name.
    SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk '/"Developer ID Application: / { print $2; exit }')
fi
[[ -n "$SIGN_IDENTITY" ]] || fail "no Developer ID Application certificate in the keychain"

APP="build/Better Tabs.app"
DMG="dist/Better-Tabs-$VERSION.dmg"
ZIP="dist/Better-Tabs-$VERSION.zip"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

notarize() {
    echo "==> Notarizing ${1:t}"
    local result id state
    # notarytool can report success for a rejected file, so read the status instead of the exit code.
    result=$(xcrun notarytool submit "$1" "${NOTARY_ARGUMENTS[@]}" --wait --timeout 30m --output-format json) || true
    state=$(plutil -extract status raw -o - - <<< "$result" 2>/dev/null) || state="no answer from Apple"
    echo "    $state"
    if [[ "$state" != Accepted ]]; then
        id=$(plutil -extract id raw -o - - <<< "$result" 2>/dev/null) || fail "notarization failed: $result"
        xcrun notarytool log "$id" "${NOTARY_ARGUMENTS[@]}" >&2 || true
        fail "Apple did not accept ${1:t}"
    fi
}

export VERSION SIGN_IDENTITY
./build.sh

codesign -d --extract-certificates="$WORK/certificate" "$APP" 2>/dev/null
EXPIRY=$(/usr/bin/openssl x509 -inform DER -in "$WORK/certificate0" -noout -enddate | cut -d= -f2)
/usr/bin/openssl x509 -inform DER -in "$WORK/certificate0" -noout -checkend $((14 * 24 * 3600)) > /dev/null \
    || fail "the signing certificate expires on $EXPIRY. Renew it first, see docs/RELEASING.md"
echo "==> Certificate is valid until $EXPIRY"

rm -rf dist
mkdir dist

if $NOTARIZE; then
    ditto -c -k --keepParent "$APP" "$WORK/app.zip"
    notarize "$WORK/app.zip"
    xcrun stapler staple -q "$APP"
fi
# Zipped after stapling, so that the app also opens without an internet connection.
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> Creating ${DMG:t}"
mkdir "$WORK/volume"
ditto "$APP" "$WORK/volume/${APP:t}"
ln -s /Applications "$WORK/volume/Applications"
for attempt in 1 2 3; do
    # On busy machines hdiutil sometimes fails with "Resource busy".
    hdiutil create -quiet -volname "Better Tabs" -srcfolder "$WORK/volume" -format UDZO -ov "$DMG" && break
    (( attempt < 3 )) || fail "hdiutil could not create the disk image"
    sleep 3
done
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
codesign --verify --strict "$DMG"

if $NOTARIZE; then
    notarize "$DMG"
    xcrun stapler staple -q "$DMG"
    echo "==> Checking what users will get"
    xcrun stapler validate -q "$APP"
    xcrun stapler validate -q "$DMG"
    spctl --assess --type execute --verbose=2 "$APP"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

(cd dist && shasum -a 256 "${DMG:t}" "${ZIP:t}" > SHA256SUMS.txt)
echo "==> Done"
ls -lh dist
$NOTARIZE || echo "NOT notarized: do not publish these files"
