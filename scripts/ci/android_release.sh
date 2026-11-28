#!/usr/bin/env bash
# ============================================================================
#  SATER Map - the signed release APK, from the signing key in secrets
#
#  Run by the release workflow (.github/workflows/release.yml), Qt for
#  Android, the SDK and the NDK in place.  The key comes from the
#  environment, as the repository secrets give it:
#
#    ANDROID_KEYSTORE_BASE64    the keystore file, in base64
#    ANDROID_KEYSTORE_PASSWORD  its password
#    ANDROID_KEY_ALIAS          the key's alias
#    ANDROID_KEY_PASSWORD       the key's password (empty: the keystore's)
#
#  The keystore is checked before the build, and what is wrong with it said
#  plainly: not a keystore (or encoded twice), a wrong password, an alias it
#  does not hold (the ones it holds are listed), a certificate in place of
#  a key, a wrong key password.  Spaces and line breaks at
#  either end of the password and alias, as a copy and paste leaves them,
#  are dropped.  Then build_android.sh, and the decoded key removed.
#
#  CHECK_ONLY=1: the checks, no build.
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
KEYSTORE="$WORK/satermap-release.keystore"

fail() { echo "::error::$*"; exit 1; }
note() { echo "::warning::$*"; }

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

trap 'rm -f "$KEYSTORE"' EXIT

[ -n "${ANDROID_KEYSTORE_BASE64:-}" ]   || fail "Secret ANDROID_KEYSTORE_BASE64 missing."
[ -n "${ANDROID_KEYSTORE_PASSWORD:-}" ] || fail "Secret ANDROID_KEYSTORE_PASSWORD missing."
[ -n "${ANDROID_KEY_ALIAS:-}" ]         || fail "Secret ANDROID_KEY_ALIAS missing."

STORE_PASS="$(trim "$ANDROID_KEYSTORE_PASSWORD")"
[ "$STORE_PASS" = "$ANDROID_KEYSTORE_PASSWORD" ] || note "ANDROID_KEYSTORE_PASSWORD had spaces or line breaks at an end: dropped."
KEY_ALIAS="$(trim "$ANDROID_KEY_ALIAS")"
[ "$KEY_ALIAS" = "$ANDROID_KEY_ALIAS" ] || note "ANDROID_KEY_ALIAS had spaces or line breaks at an end: dropped."
KEY_PASS="$(trim "${ANDROID_KEY_PASSWORD:-}")"
[ -n "$KEY_PASS" ] || KEY_PASS="$STORE_PASS"

# ---- the file -----------------------------------------------------------------
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode --ignore-garbage > "$KEYSTORE" 2>/dev/null \
    || fail "ANDROID_KEYSTORE_BASE64 is not base64 text."
SIZE="$(wc -c < "$KEYSTORE")"
[ "$SIZE" -gt 0 ] || fail "ANDROID_KEYSTORE_BASE64 decodes to nothing."
MAGIC="$(head -c 4 "$KEYSTORE" | od -An -tx1 | tr -d ' \n')"
case "$MAGIC" in
    feedfeed) FORMAT="JKS" ;;
    cececece) FORMAT="JCEKS" ;;
    30*)      FORMAT="PKCS12" ;;
    *)
        if ! LC_ALL=C grep -q '[^A-Za-z0-9+/=[:space:]]' "$KEYSTORE"; then
            fail "ANDROID_KEYSTORE_BASE64 decodes to base64 text again: it was encoded twice. Encode the keystore file itself, once."
        fi
        fail "ANDROID_KEYSTORE_BASE64 decodes to $SIZE bytes that are no keystore (they start with $MAGIC). Encode the .keystore file itself."
        ;;
esac
echo "Keystore: $FORMAT, $SIZE bytes."

# ---- the password ---------------------------------------------------------------
if ! OUT="$(keytool -list -keystore "$KEYSTORE" -storepass "$STORE_PASS" 2>&1)"; then
    WHY="$(printf '%s\n' "$OUT" | sed -n 's/^keytool error: //p' | head -1)"
    fail "The keystore does not open with ANDROID_KEYSTORE_PASSWORD (keytool: ${WHY:-no reason given}). It is the password chosen when the keystore was made (build_android.sh's default, unless KEY_PASS was set for --setup)."
fi

# ---- the alias ------------------------------------------------------------------
# keytool finds an alias whatever its case; the keystore's own spelling is
# then used for the build.
if ! keytool -list -keystore "$KEYSTORE" -storepass "$STORE_PASS" -alias "$KEY_ALIAS" >/dev/null 2>&1; then
    ALIASES="$(keytool -list -v -keystore "$KEYSTORE" -storepass "$STORE_PASS" 2>/dev/null \
               | sed -n 's/^Alias name: //p' | paste -sd ',' - | sed 's/,/, /g')"
    fail "The keystore has no key ANDROID_KEY_ALIAS. Its keys: ${ALIASES:-none}. Put one of them in ANDROID_KEY_ALIAS."
fi
KEY_ALIAS="$(keytool -list -v -keystore "$KEYSTORE" -storepass "$STORE_PASS" -alias "$KEY_ALIAS" 2>/dev/null \
             | sed -n 's/^Alias name: //p' | head -1)"
if ! keytool -list -v -keystore "$KEYSTORE" -storepass "$STORE_PASS" -alias "$KEY_ALIAS" 2>/dev/null \
     | grep -q '^Entry type: PrivateKeyEntry'; then
    fail "ANDROID_KEY_ALIAS names a certificate, not a private key: nothing to sign with."
fi

# ---- the key's password ---------------------------------------------------------
if [ "$FORMAT" = "PKCS12" ] && [ "$KEY_PASS" != "$STORE_PASS" ]; then
    # A PKCS12 keystore has one password for all; keytool ignores another.
    note "ANDROID_KEY_PASSWORD differs from ANDROID_KEYSTORE_PASSWORD, but a PKCS12 keystore has one password: the keystore's is used."
    KEY_PASS="$STORE_PASS"
fi
if ! OUT="$(keytool -certreq -keystore "$KEYSTORE" -storepass "$STORE_PASS" -alias "$KEY_ALIAS" \
                    -keypass "$KEY_PASS" -file /dev/null 2>&1)"; then
    WHY="$(printf '%s\n' "$OUT" | sed -n 's/^keytool error: //p' | head -1)"
    if [ -z "${ANDROID_KEY_PASSWORD:-}" ]; then
        fail "The key does not open with the keystore's password (keytool: ${WHY:-no reason given}): put its own in the secret ANDROID_KEY_PASSWORD."
    fi
    fail "The key does not open with ANDROID_KEY_PASSWORD (keytool: ${WHY:-no reason given})."
fi
echo "Signing key: found, and it opens."

[ "${CHECK_ONLY:-0}" = "1" ] && exit 0

# ---- the build ------------------------------------------------------------------
export KEYSTORE KEY_ALIAS STORE_PASS KEY_PASS
bash "$ROOT/build_android.sh"
