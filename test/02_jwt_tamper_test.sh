#!/usr/bin/env bash
# =============================================================
# TEST 2 - JWT signature tamper rejection
# Proves a token with a modified role and the original signature is rejected.
# =============================================================

### ---- CONFIG: EDIT THESE ---------------------------------
BASE_URL="https://secure-logy-dm.polandcentral.cloudapp.azure.com"
LOGIN_PATH="/api/auth/login"
PROTECTED_ADMIN_ENDPOINT="/api/users"
SELF_ENDPOINT="/api/users/me"        # should show YOUR OWN role in the response
TEST_EMAIL="test@gmail.com"
TEST_PASSWORD="testtest"
### -----------------------------------------------------------

set -euo pipefail

echo "[1/6] Logging in..."
COOKIE_JAR=$(mktemp)
LOGIN_BODY=$(mktemp)
TAMPER_RESPONSE_FILE=$(mktemp)
trap 'rm -f "$COOKIE_JAR" "$LOGIN_BODY" "$TAMPER_RESPONSE_FILE"' EXIT
LOGIN_STATUS=$(curl -sS -o "$LOGIN_BODY" -c "$COOKIE_JAR" -w "%{http_code}" \
  -X POST "${BASE_URL}${LOGIN_PATH}" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"${TEST_EMAIL}\",\"password\":\"${TEST_PASSWORD}\"}")

ACCESS_TOKEN=$(awk 'tolower($0) ~ /accesstoken/ {print $NF; exit}' "$COOKIE_JAR")
if [ -z "$ACCESS_TOKEN" ]; then
  echo "Login failed (HTTP ${LOGIN_STATUS}) - no access token was issued."
  cat "$LOGIN_BODY"
  exit 1
fi

echo ""
echo "[2/6] Checking YOUR account's actual role via ${SELF_ENDPOINT}..."
curl -s -X GET "${BASE_URL}${SELF_ENDPOINT}" -H "Cookie: accessToken=${ACCESS_TOKEN}"
echo ""
echo "--> Look for a \"role\" field above. If it says ADMIN, that explains the"
echo "    200 on the admin endpoint - this account is simply not a USER account."

echo ""
echo "[3/6] Decoding the REAL token's payload directly (no tampering)..."
python3 - "$ACCESS_TOKEN" <<'PY'
import sys, base64, json
token = sys.argv[1]
_, payload_b64, _ = token.split(".")
payload_b64 += "=" * (-len(payload_b64) % 4)
print(json.loads(base64.urlsafe_b64decode(payload_b64)))
PY

echo ""
echo "[4/6] Building tampered token and decoding IT to confirm tampering worked..."
TAMPERED_TOKEN=$(python3 - "$ACCESS_TOKEN" <<'PY'
import sys, base64, json
token = sys.argv[1]
header_b64, payload_b64, sig_b64 = token.split(".")
def dec(s):
    s += "=" * (-len(s) % 4)
    return base64.urlsafe_b64decode(s)
def enc(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()
payload = json.loads(dec(payload_b64))
payload["role"] = "ADMIN"
new_payload_b64 = enc(json.dumps(payload, separators=(",", ":")).encode())
print(f"{header_b64}.{new_payload_b64}.{sig_b64}")
PY
)
echo "Tampered token payload decodes to:"
python3 - "$TAMPERED_TOKEN" <<'PY'
import sys, base64, json
token = sys.argv[1]
_, payload_b64, _ = token.split(".")
payload_b64 += "=" * (-len(payload_b64) % 4)
print(json.loads(base64.urlsafe_b64decode(payload_b64)))
PY
echo "--> Confirm this shows role: ADMIN. If it does, tampering DID work,"
echo "    and the question is purely whether the backend checks the signature."

echo ""
echo "[5/6] Sending the tampered token to the protected admin endpoint..."
TAMPER_STATUS=$(curl -sS -o "$TAMPER_RESPONSE_FILE" -w "%{http_code}" \
  -X GET "${BASE_URL}${PROTECTED_ADMIN_ENDPOINT}" \
  -H "Cookie: accessToken=${TAMPERED_TOKEN}")
TAMPER_BODY=$(cat "$TAMPER_RESPONSE_FILE")
echo "Tampered token -> HTTP ${TAMPER_STATUS} | ${TAMPER_BODY}"
if [ "$TAMPER_STATUS" = "401" ]; then
  echo "PASS: the altered JWT signature was rejected."
else
  echo "FAIL: expected HTTP 401 for a tampered JWT."
fi

echo ""
echo "[6/6] Control test: calling the admin endpoint with NO cookie at all..."
curl -s -o /dev/null -w "No auth at all -> HTTP %{http_code}\n" \
  -X GET "${BASE_URL}${PROTECTED_ADMIN_ENDPOINT}"
echo "--> If THIS also returns 200, the route requires no authentication at all"
echo "    (a bigger problem than JWT signature checking)."
echo "--> If THIS returns 401 but the tampered token returned 200, the"
echo "    signature check is broken/missing specifically for a forged-but-"
echo "    signed-looking token - that is the real, reportable vulnerability."

echo ""
echo "Logging out the test session..."
curl -sS -b "$COOKIE_JAR" -X POST "${BASE_URL}/api/auth/logout" > /dev/null

[ "$TAMPER_STATUS" = "401" ]