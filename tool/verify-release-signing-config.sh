#!/usr/bin/env bash
# D165 / AC-177..AC-180: fast CI check on the AGP release signing configuration.
# The full cryptographic artifact gate is tool/verify-release-signing.sh,
# run locally against the built release APK (avoids a 37 min cold CI build).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
GRADLE="$ROOT/android/app/build.gradle.kts"

check() {
  local label="$1"
  shift
  if "$@"; then
    printf 'PASS  %s\n' "$label"
  else
    printf 'FAIL  %s\n' "$label" >&2
    exit 1
  fi
}

check "AC-177: v1 JAR signing enabled in release config" \
  grep -q 'enableV1Signing = true' "$GRADLE"
check "AC-179: v2 signing enabled in release config" \
  grep -q 'enableV2Signing = true' "$GRADLE"
check "AC-180: v3 signing enabled in release config" \
  grep -q 'enableV3Signing = true' "$GRADLE"
check "D46/SEC-02: fail-fast unsigned release guard" \
  grep -q 'Release signing requires LOCUS_KEYSTORE and LOCUS_STORE_PASSWORD' "$GRADLE"
check "D165: full signing verification gate present" \
  test -x "$ROOT/tool/verify-release-signing.sh"

printf 'SIGNING CONFIG CHECK: PASS\n'
