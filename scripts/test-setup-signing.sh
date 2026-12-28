#!/bin/zsh
# Tests scripts/setup-signing.sh from start to finish without Apple or GitHub.
#
# A throwaway certificate authority plays Apple, and stand-ins for gh, curl, security and xcrun record what they are
# given. HOME points to a temporary folder. The script only runs once a year, so CI makes sure that it still works.
set -euo pipefail
cd "${0:A:h}/.."

SETUP="$PWD/scripts/setup-signing.sh"
T=$(mktemp -d)
OPENSSL=/usr/bin/openssl
KEYCHAIN="$T/test.keychain-db"
cleanup() { security delete-keychain "$KEYCHAIN" 2>/dev/null || true; rm -rf "$T" }
trap cleanup EXIT
fail() { echo "FAILED: $*" >&2; exit 1 }

# --- Stand-ins

mkdir -p "$T/bin" "$T/home" "$T/secrets"
export CALLS="$T/calls" SECRETS="$T/secrets" FAKE_APPLE="$T"
touch "$CALLS"
cat > "$T/bin/gh" <<'STUB'
#!/bin/zsh
echo "gh $*" >> "$CALLS"
case "$1 $2" in
    "repo view") echo "someone/better-tabs" ;;
    "secret set") cat > "$SECRETS/$3" ;;
esac
STUB
printf '#!/bin/zsh\ncat "$FAKE_APPLE/g2.cer"\n' > "$T/bin/curl"
printf '#!/bin/zsh\ncat "$FAKE_APPLE/root.pem"\n' > "$T/bin/security"
printf '#!/bin/zsh\necho "xcrun $*" >> "$CALLS"\n' > "$T/bin/xcrun"
printf '#!/bin/zsh\n' > "$T/bin/tmutil"
chmod +x "$T"/bin/*

setup() { HOME="$T/home" PATH="$T/bin:$PATH" "$SETUP" "$@" }

# --- A fake Apple: one root, the G2 authority and the old one

make_authority() { # name, subject, signing authority
    "$OPENSSL" req -new -newkey rsa:2048 -nodes -keyout "$T/$1.key" -subj "$2" -out "$T/$1.csr" 2>/dev/null
    local signer=(-signkey "$T/$1.key")
    [[ -n "${3:-}" ]] && signer=(-CA "$T/$3.pem" -CAkey "$T/$3.key" -CAcreateserial)
    "$OPENSSL" x509 -req -sha256 -days 30 -in "$T/$1.csr" "${signer[@]}" \
        -extfile <(echo "basicConstraints=critical,CA:TRUE") -out "$T/$1.pem" 2>/dev/null
}
# Apple takes only the public key from a request, sets its own subject and adds a private critical extension.
issue() { # private key, authority, output
    "$OPENSSL" req -new -key "$1" -subj "/CN=Developer ID Application: Test (TEAM123456)" -out "$T/issue.csr"
    "$OPENSSL" x509 -req -sha256 -days 30 -in "$T/issue.csr" -CA "$T/$2.pem" -CAkey "$T/$2.key" -CAcreateserial \
        -extfile <(printf '%s\n' keyUsage=critical,digitalSignature extendedKeyUsage=critical,codeSigning \
            1.2.840.113635.100.6.1.13=critical,ASN1:NULL) \
        -outform DER -out "$3" 2>/dev/null
}
make_authority root "/CN=Apple Root CA"
make_authority g2 "/CN=Developer ID Certification Authority/OU=G2" root
make_authority old "/CN=Developer ID Certification Authority/OU=Apple Certification Authority" root
make_authority forged "/CN=Developer ID Certification Authority/OU=G2" # right name, but not signed by Apple
"$OPENSSL" x509 -in "$T/g2.pem" -outform DER -out "$T/g2.cer"
"$OPENSSL" genrsa -out "$T/other.key" 2048 2>/dev/null
"$OPENSSL" ecparam -name prime256v1 -genkey -noout | "$OPENSSL" pkcs8 -topk8 -nocrypt -out "$T/AuthKey_ABCDE12345.p8"

# --- request

REQUEST="$T/home/better-tabs-signing/upload-this-to-apple.certSigningRequest"
KEY="$T/home/better-tabs-signing/private-key.pem"
setup request > "$T/output"
[[ $(stat -f %Lp "$KEY") == 600 && $(stat -f %Lp "${KEY:h}") == 700 ]] || fail "the private key is readable by others"
cp "$KEY" "$T/key-copy"
setup request >> "$T/output"
cmp -s "$KEY" "$T/key-copy" || fail "a second request replaced the key"
"$OPENSSL" req -in "$REQUEST" -noout -verify > /dev/null 2>&1 || fail "the request is not valid"
[[ "$("$OPENSSL" req -in "$REQUEST" -noout -pubkey)" == "$("$OPENSSL" rsa -in "$KEY" -pubout 2>/dev/null)" ]] \
    || fail "the request does not belong to the key"
echo "ok: request makes one private key and keeps it"

# --- upload refuses the wrong files, before contacting GitHub

ANSWERS=$'\n01234567-89ab-cdef-0123-456789abcdef\n'
refuses() { # description, expected message, arguments
    local description=$1 message=$2; shift 2
    if setup upload "$@" <<< "$ANSWERS" > "$T/refusal" 2>&1; then fail "accepted $description"; fi
    grep -q "$message" "$T/refusal" || { cat "$T/refusal"; fail "wrong message for $description" }
    ! grep -q '^gh' "$CALLS" || fail "contacted GitHub with $description"
    [[ -f "$KEY" ]] || fail "removed the key after $description"
    echo "ok: refuses $description"
}
issue "$KEY" g2 "$T/good.cer"
issue "$KEY" old "$T/old.cer"
issue "$T/other.key" g2 "$T/other.cer"
issue "$KEY" forged "$T/forged.cer"
refuses "a certificate from the old authority" "G2 Sub-CA" "$T/old.cer" "$T/AuthKey_ABCDE12345.p8"
refuses "a forged certificate" "not valid" "$T/forged.cer" "$T/AuthKey_ABCDE12345.p8"
refuses "a certificate for another key" "different request" "$T/other.cer" "$T/AuthKey_ABCDE12345.p8"
refuses "a file that is not a certificate" "not a certificate" "$T/AuthKey_ABCDE12345.p8" "$T/AuthKey_ABCDE12345.p8"
refuses "a file that is not an API key" "not a private key" "$T/good.cer" "$T/good.cer"

# --- upload

setup upload "$T/good.cer" "$T/AuthKey_ABCDE12345.p8" <<< "$ANSWERS" >> "$T/output" 2>&1 || { cat "$T/output"; fail "upload" }
[[ "$(ls "$SECRETS" | xargs)" == "MACOS_CERTIFICATE MACOS_CERTIFICATE_PWD NOTARY_ISSUER_ID NOTARY_KEY NOTARY_KEY_ID" ]] \
    || fail "unexpected secrets: $(ls "$SECRETS" | xargs)"
[[ "$(<"$SECRETS/NOTARY_KEY_ID")" == ABCDE12345 ]] || fail "the key ID was not taken from the file name"
cmp -s "$SECRETS/NOTARY_KEY" "$T/AuthKey_ABCDE12345.p8" || fail "the API key changed on the way"
grep -q -- '--env release' "$CALLS" || fail "secrets were not limited to the release environment"
grep -q 'POST .*deployment-branch-policies' "$CALLS" || fail "the environment was not limited to tags"
[[ ! -e "$T/home/better-tabs-signing" ]] || fail "temporary files were left behind"
[[ -f "$T/good.cer" && -f "$T/AuthKey_ABCDE12345.p8" ]] || fail "removed the owner's files"
PASSWORD=$(<"$SECRETS/MACOS_CERTIFICATE_PWD")
if grep -qF -e "$PASSWORD" "$T/output" "$CALLS" || grep -q 'PRIVATE KEY' "$T/output" "$CALLS"; then fail "printed a secret"; fi
echo "ok: upload stores five secrets, prints none and cleans up"

# --- macOS can import the result, with its intermediate certificate

base64 -d -i "$SECRETS/MACOS_CERTIFICATE" -o "$T/bundle.p12"
security create-keychain -p test "$KEYCHAIN"
security import "$T/bundle.p12" -P "$PASSWORD" -f pkcs12 -k "$KEYCHAIN" -T /usr/bin/codesign > /dev/null
security find-identity -p codesigning "$KEYCHAIN" | grep -q "Developer ID Application: Test" || fail "no identity after import"
security find-certificate -c "Developer ID Certification Authority" "$KEYCHAIN" > /dev/null || fail "no intermediate after import"
echo "ok: macOS imports the certificate"
