#!/usr/bin/env bash
# =============================================================
# TEST 4 - OAuth "state" CSRF protection
# Calls the OAuth callback with a forged/missing state value and
# with no matching auth-request cookie, simulating an attacker
# tricking a victim's browser into visiting the callback URL.
# =============================================================

### ---- CONFIG: EDIT THESE ---------------------------------
BASE_URL="https://secure-logy-dm.polandcentral.cloudapp.azure.com"
CALLBACK_PATH="/api/auth/google/callback"   # or /auth/github/callback
FAKE_CODE="fake-authorization-code-value"
FAKE_STATE="attacker-controlled-state-12345"
### -----------------------------------------------------------

set -euo pipefail
BODY1=$(mktemp)
BODY2=$(mktemp)
trap 'rm -f "$BODY1" "$BODY2"' EXIT

echo "[1/2] Calling callback with a forged state and NO auth-request cookie..."
HTTP1=$(curl -sS -o "$BODY1" -w "%{http_code}" \
  "${BASE_URL}${CALLBACK_PATH}?code=${FAKE_CODE}&state=${FAKE_STATE}")
echo "No cookie, forged state -> HTTP ${HTTP1}"
cat "$BODY1"
echo ""

echo "[2/2] Calling callback with NO state parameter at all..."
HTTP2=$(curl -sS -o "$BODY2" -w "%{http_code}" \
  "${BASE_URL}${CALLBACK_PATH}?code=${FAKE_CODE}")
echo "No state param -> HTTP ${HTTP2}"
cat "$BODY2"
echo ""

PASS=true
for code in "$HTTP1" "$HTTP2"; do
  if [[ "$code" != "400" && "$code" != "401" ]]; then
    PASS=false
  fi
done

if [[ "$PASS" == true ]]; then
  echo "PASS: both callback requests were rejected without an auth-request cookie."
else
  echo "FAIL: expected HTTP 400 or 401 for both unauthenticated callback requests."
fi

[[ "$PASS" == true ]]
