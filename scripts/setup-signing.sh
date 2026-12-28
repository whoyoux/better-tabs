#!/bin/zsh
# Creates the signing key for releases and stores it on GitHub. Run it yourself, in your own terminal.
# docs/RELEASING.md explains when it is needed.
#
#   scripts/setup-signing.sh request
#       Makes a new private key and a certificate request to upload to Apple.
#
#   scripts/setup-signing.sh upload <certificate.cer> <AuthKey_XXXXXXXXXX.p8>
#       Checks both files, stores them as secrets of the GitHub environment "release" and removes the private key
#       from this Mac.
#
# It never prints a secret and never changes your keychains.
set -euo pipefail
umask 077

WORK="$HOME/better-tabs-signing"
KEY="$WORK/private-key.pem"
REQUEST="$WORK/upload-this-to-apple.certSigningRequest"
ENVIRONMENT=release
INTERMEDIATE_URL=https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
# Apple's LibreSSL. Homebrew's OpenSSL 3 writes .p12 files that macOS cannot import.
OPENSSL=/usr/bin/openssl

fail() { echo "error: $*" >&2; exit 1 }

request() {
    if [[ -e "$KEY" ]]; then
        echo "A request is already waiting, so nothing new was made."
        echo "To start over, delete $WORK and run this again."
    else
        mkdir -p "$WORK"
        chmod 700 "$WORK"
        tmutil addexclusion "$WORK" &> /dev/null &! # keeps the key out of Time Machine; takes ten seconds
        "$OPENSSL" genrsa -out "$KEY" 2048 2>/dev/null
        "$OPENSSL" req -new -sha256 -key "$KEY" -subj "/CN=Better Tabs Releases" -out "$REQUEST"
    fi
    cat <<TEXT

1. Open https://developer.apple.com/account/resources/certificates/add
   Choose "Developer ID Application". If asked for an intermediary, choose "G2 Sub-CA".
   Upload this file, then download the certificate (.cer):
     $REQUEST

2. Open https://appstoreconnect.apple.com/access/integrations/api
   Under "Team Keys", generate a key named "better-tabs-notary" with "Developer" access.
   Download it (.p8). Apple allows that only once. Keep the page open: the next step asks for the Issuer ID.

3. Run, with your two downloaded files:
     scripts/setup-signing.sh upload ~/Downloads/developerID_application.cer ~/Downloads/AuthKey_XXXXXXXXXX.p8
TEXT
}

upload() {
    local certificate_file=$1 api_key=$2
    [[ -f "$KEY" ]] || fail "no private key in $WORK, run '$0 request' first"
    [[ -f "$certificate_file" ]] || fail "no such file: $certificate_file"
    [[ -f "$api_key" ]] || fail "no such file: $api_key"

    local certificate="$WORK/certificate.pem" intermediate="$WORK/intermediate.pem" roots="$WORK/roots.pem"
    local bundle="$WORK/bundle.p12"

    echo "==> Checking the certificate"
    "$OPENSSL" x509 -inform DER -in "$certificate_file" -out "$certificate" 2>/dev/null \
        || fail "$certificate_file is not a certificate"
    [[ "$("$OPENSSL" x509 -in "$certificate" -noout -pubkey)" == "$("$OPENSSL" rsa -in "$KEY" -pubout 2>/dev/null)" ]] \
        || fail "this certificate was made from a different request, not from $REQUEST"
    local subject=$("$OPENSSL" x509 -in "$certificate" -noout -subject)
    [[ "$subject" == *"CN=Developer ID Application: "* ]] \
        || fail "this is not a Developer ID Application certificate: $subject"

    curl -fsSL "$INTERMEDIATE_URL" | "$OPENSSL" x509 -inform DER -out "$intermediate" \
        || fail "could not download Apple's G2 certificate"
    security find-certificate -a -c "Apple Root CA" -p /System/Library/Keychains/SystemRootCertificates.keychain > "$roots"
    [[ "$("$OPENSSL" x509 -in "$certificate" -noout -issuer_hash)" == "$("$OPENSSL" x509 -in "$intermediate" -noout -subject_hash)" ]] \
        || fail "not issued by Apple's G2 authority. Create it again and choose \"G2 Sub-CA\"."
    # When a chain does not verify, Apple's LibreSSL asks macOS for a second opinion, and macOS still trusts the old
    # authority. Turn that off, and do not rely on the exit code alone.
    # -ignore_critical: Apple's certificates carry private critical extensions that OpenSSL does not know.
    local verdict
    verdict=$(OPENSSL_X509_TEA_DISABLE=1 "$OPENSSL" verify -ignore_critical -CAfile "$roots" -untrusted "$intermediate" "$certificate" 2>&1) || true
    [[ "$verdict" == "$certificate: OK" ]] || fail "the certificate is not valid: $verdict"
    echo "    ${subject#*CN=}" | cut -d/ -f1
    echo "    valid until $("$OPENSSL" x509 -in "$certificate" -noout -enddate | cut -d= -f2)"

    echo "==> Checking the App Store Connect key"
    "$OPENSSL" pkey -in "$api_key" -noout 2>/dev/null || fail "$api_key is not a private key"
    local key_id="" issuer_id="" suggested=""
    [[ "${api_key:t}" =~ '^AuthKey_([A-Z0-9]+)\.p8$' ]] && suggested=$match[1]
    read -r "key_id?    Key ID${suggested:+ [$suggested]}: "
    key_id=${key_id:-$suggested}
    [[ "$key_id" =~ '^[A-Z0-9]{8,}$' ]] || fail "that does not look like a Key ID"
    read -r "issuer_id?    Issuer ID: "
    [[ "$issuer_id" =~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' ]] || fail "that does not look like an Issuer ID"
    xcrun notarytool history --key "$api_key" --key-id "$key_id" --issuer "$issuer_id" > /dev/null \
        || fail "Apple did not accept this key. Check both IDs, and that it is a team key."

    echo "==> Storing the secrets on GitHub"
    local repository
    repository=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
    local settings="repos/$repository/environments/$ENVIRONMENT"
    # Only workflows started by a v* tag can read the secrets.
    gh api --silent --method PUT "$settings" --input - \
        <<< '{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}'
    if [[ -z "$(gh api "$settings/deployment-branch-policies" --jq '.branch_policies[] | select(.name == "v*" and .type == "tag") | .id')" ]]; then
        gh api --silent --method POST "$settings/deployment-branch-policies" --input - <<< '{"name": "v*", "type": "tag"}'
    fi

    local password
    password=$("$OPENSSL" rand -hex 24)
    # The password goes through the environment, because arguments are visible to every user of this Mac.
    P12_PASSWORD="$password" "$OPENSSL" pkcs12 -export -inkey "$KEY" -in "$certificate" -certfile "$intermediate" \
        -name "Better Tabs Releases" -passout env:P12_PASSWORD -out "$bundle"

    store() { gh secret set "$1" --env "$ENVIRONMENT" --repo "$repository" > /dev/null; echo "    $1" }
    base64 -i "$bundle" | store MACOS_CERTIFICATE
    print -rn -- "$password" | store MACOS_CERTIFICATE_PWD
    store NOTARY_KEY < "$api_key"
    print -rn -- "$key_id" | store NOTARY_KEY_ID
    print -rn -- "$issuer_id" | store NOTARY_ISSUER_ID

    # Only files this script made. Anything else in the folder stays.
    rm -f "$KEY" "$REQUEST" "$certificate" "$intermediate" "$roots" "$bundle"
    rmdir "$WORK" 2>/dev/null || echo "note: $WORK still holds files that this script did not make"

    cat <<TEXT

Done. The private key was removed from this Mac and now exists only on GitHub.
Move $api_key to a password manager, or delete it.
TEXT
}

case "${1:-}" in
    request) request ;;
    upload) (( $# == 3 )) || fail "usage: $0 upload <certificate.cer> <AuthKey_XXXXXXXXXX.p8>"; upload "$2" "$3" ;;
    *) sed -n '2,/^set -/p' "$0" | sed -n 's/^# \{0,1\}//p'; exit 2 ;;
esac
