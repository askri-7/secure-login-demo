#!/usr/bin/env bash
# =============================================================
# TEST 1 - Login lockout / brute-force protection
# Proves: 3 failed attempts -> 15 min lockout.
# =============================================================

### ---- CONFIG: EDIT THESE ---------------------------------
BASE_URL="https://secure-logy-dm.polandcentral.cloudapp.azure.com"   # no trailing slash
LOGIN_PATH="/api/auth/login"
TEST_EMAIL="test@gmail.com"      # an existing, real account
WRONG_PASSWORD="definitely-wrong-password"
ATTEMPTS=4                                   # 3 failures, then 1 lockout check
### -----------------------------------------------------------

set -euo pipefail
OUT_FILE="logs/lockout_test_results_$(date +%Y%m%d_%H%M%S).log"
RESPONSE_FILE=$(mktemp)
CURL_ERROR=$(mktemp)
trap 'rm -f "$RESPONSE_FILE" "$CURL_ERROR"' EXIT
HTTP_CODES=()

echo "Target: ${BASE_URL}${LOGIN_PATH}" | tee "$OUT_FILE"
echo "User:   ${TEST_EMAIL}"            | tee -a "$OUT_FILE"
echo "----------------------------------------" | tee -a "$OUT_FILE"

for i in $(seq 1 "$ATTEMPTS"); do
  START=$(date +%s.%N)
  if ! HTTP_CODE=$(curl -sS --connect-timeout 8 --max-time 30 \
    -o "$RESPONSE_FILE" -w "%{http_code}" \
    -X POST "${BASE_URL}${LOGIN_PATH}" \
    -H "Content-Type: application/json" \
    -d "{\"email\":\"${TEST_EMAIL}\",\"password\":\"${WRONG_PASSWORD}\"}" \
    2>"$CURL_ERROR"); then
    ERROR=$(cat "$CURL_ERROR")
    echo "Request failed: ${ERROR}" | tee -a "$OUT_FILE" >&2
    exit 1
  fi
  END=$(date +%s.%N)
  ELAPSED=$(echo "$END - $START" | bc)

  BODY=$(cat "$RESPONSE_FILE")
  HTTP_CODES+=("$HTTP_CODE")
  LINE="Attempt #${i} | HTTP ${HTTP_CODE} | ${ELAPSED}s | ${BODY}"
  echo "$LINE" | tee -a "$OUT_FILE"
  if [[ "$i" -lt "$ATTEMPTS" ]]; then
    sleep 1
  fi
done

echo "----------------------------------------" | tee -a "$OUT_FILE"
PASS=true
for i in 1 2 3; do
  if [[ "${HTTP_CODES[$((i - 1))]}" != "401" ]]; then
    PASS=false
  fi
done

if [[ "${HTTP_CODES[3]}" != "401" ]] || ! grep -qi 'lock' "$RESPONSE_FILE"; then
  PASS=false
fi

if [[ "$PASS" == true ]]; then
  echo "PASS: attempts 1-3 were rejected; attempt 4 confirmed account lockout." | tee -a "$OUT_FILE"
else
  echo "FAIL: expected three 401 failures followed by a 401 lockout response." | tee -a "$OUT_FILE"
fi
echo "Results saved to: $OUT_FILE"

[[ "$PASS" == true ]]
