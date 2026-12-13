#!/usr/bin/env bash
# =============================================================
# TEST 3 - Refresh token rotation / replay protection
# Logs in, calls /auth/refresh once (rotates the token), then
# tries to reuse the OLD refresh token a second time.
# Writes a clean markdown report with pass/fail ticks.
# =============================================================

### ---- CONFIG: EDIT THESE ---------------------------------
BASE_URL="https://secure-logy-dm.polandcentral.cloudapp.azure.com"
LOGIN_PATH="/api/auth/login"
REFRESH_PATH="/api/auth/refresh"
TEST_EMAIL="test@gmail.com"
TEST_PASSWORD="testtest"
### -----------------------------------------------------------

set -uo pipefail
OUT_FILE="refresh_token_report_$(date +%Y%m%d_%H%M%S).md"
JAR_LOGIN=$(mktemp)
JAR_ROTATED=$(mktemp)
LOGIN_BODY=$(mktemp)
REPLAY_BODY=$(mktemp)
trap 'rm -f "$JAR_LOGIN" "$JAR_ROTATED" "$LOGIN_BODY" "$REPLAY_BODY"' EXIT

echo "[1/3] Logging in to obtain the original refresh token..."
LOGIN_HTTP=$(curl -sS -o "$LOGIN_BODY" -w "%{http_code}" -c "$JAR_LOGIN" \
  -X POST "${BASE_URL}${LOGIN_PATH}" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"${TEST_EMAIL}\",\"password\":\"${TEST_PASSWORD}\"}")

OLD_REFRESH=$(grep -i refreshToken "$JAR_LOGIN" | awk '{print $NF}')
if [ -z "$OLD_REFRESH" ]; then
  echo "Login failed (HTTP ${LOGIN_HTTP}) or no refreshToken cookie found."
  echo "Check credentials/lockout status, then rerun."
  exit 1
fi
echo "Original refresh token (truncated): ${OLD_REFRESH:0:15}..."

echo ""
echo "[2/3] Calling /auth/refresh with the ORIGINAL token (first use, expect rotation)..."
HTTP1=$(curl -sS -o /dev/null -w "%{http_code}" -c "$JAR_ROTATED" \
  -X POST "${BASE_URL}${REFRESH_PATH}" \
  -H "Cookie: refreshToken=${OLD_REFRESH}")
echo "First use -> HTTP ${HTTP1}"

echo ""
echo "[3/3] Replaying the SAME original token again (expect rejection)..."
HTTP2=$(curl -sS -o "$REPLAY_BODY" -w "%{http_code}" \
  -X POST "${BASE_URL}${REFRESH_PATH}" \
  -H "Cookie: refreshToken=${OLD_REFRESH}")
REPLAY_MSG=$(cat "$REPLAY_BODY")
echo "Replay -> HTTP ${HTTP2}"

PASS1=0
if [ "$HTTP1" = "200" ] || [ "$HTTP1" = "201" ]; then PASS1=1; fi
PASS2=0
if [ "$HTTP2" = "401" ]; then PASS2=1; fi
OVERALL="NEEDS REVIEW"
[ "$PASS1" -eq 1 ] && [ "$PASS2" -eq 1 ] && OVERALL="PASS"

{
echo "# Refresh token rotation / replay protection — observed results"
echo ""
echo "- **Target:** \`${BASE_URL}${REFRESH_PATH}\`"
echo "- **Account tested:** \`${TEST_EMAIL}\`"
echo "- **Date:** $(date)"
echo ""
echo "| Step | Action | HTTP | Expected | Result |"
echo "|---|---|---|---|---|"
echo "| 1 | Login, obtain original refresh token | — | — | \`${OLD_REFRESH:0:15}...\` |"
echo "| 2 | First use of original token | ${HTTP1} | 200/201 | $([ "$PASS1" -eq 1 ] && echo "✅ rotated" || echo "❌ unexpected") |"
echo "| 3 | Replay of the SAME original token | ${HTTP2} | 401 | $([ "$PASS2" -eq 1 ] && echo "✅ rejected" || echo "❌ unexpected: ${REPLAY_MSG}") |"
echo ""
echo "## Verdict"
echo ""
if [ "$OVERALL" == "PASS" ]; then
  echo "**PASS** — the original refresh token was accepted exactly once, then correctly"
  echo "rejected on replay, confirming single-use rotation as documented in Section 3.4."
else
  echo "**NEEDS REVIEW** — one of the two steps did not match the expected behavior."
  echo "Check the account isn't locked, and that \`REFRESH_PATH\` is correct."
fi
} > "$OUT_FILE"

cat "$OUT_FILE"
ROTATED_REFRESH=$(awk 'tolower($0) ~ /refreshtoken/ {print $NF; exit}' "$JAR_ROTATED")
if [ -n "$ROTATED_REFRESH" ]; then
  curl -sS -X POST "${BASE_URL}/api/auth/logout" \
    -H "Cookie: refreshToken=${ROTATED_REFRESH}" > /dev/null
  echo "Rotated test session logged out."
fi
echo ""
echo "Report saved to: $OUT_FILE"