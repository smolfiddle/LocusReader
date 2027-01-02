#!/usr/bin/env bash
# D165 / D314 / AC-177..AC-181: release APK signing and integrity verification gate.
# Verifies v1 JAR, v2 and v3 APK Signature Schemes, certificate continuity,
# version metadata, no INTERNET permission, and third-party notices parity.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
APK="${1:-$ROOT/build/app/outputs/flutter-apk/app-release.apk}"
EXPECTED_CERT="${EXPECTED_CERT:-90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea}"
EXPECTED_VERSION="${EXPECTED_VERSION:-1.5.3}"
EXPECTED_CODE="${EXPECTED_CODE:-16}"

if [ ! -f "$APK" ]; then
  printf 'SIGNING GATE: FAIL (missing APK: %s)\n' "$APK" >&2
  exit 1
fi

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/home/jjjarder/Android/Sdk}}"
BUILD_TOOLS="$(find "$SDK/build-tools" -maxdepth 1 -mindepth 1 -type d | sort -V | tail -1)"
APKSIGNER="$BUILD_TOOLS/apksigner"
AAPT="$BUILD_TOOLS/aapt"

printf '==> APK: %s\n' "$APK"
APKSIGNER_OUT="$("$APKSIGNER" verify --verbose --min-sdk-version 23 --print-certs "$APK")"
printf '%s\n' "$APKSIGNER_OUT"

check() {
  local label="$1"
  shift
  if "$@"; then
    printf 'PASS  %s\n' "$label"
  else
    printf 'FAIL  %s\n' "$label" >&2
    printf 'SIGNING GATE: FAIL\n' >&2
    exit 1
  fi
}

check "AC-177: v1 JAR certificate entries present" \
  bash -c "unzip -l \"\$1\" | grep -Eq 'META-INF/[^/]+\\.RSA' && unzip -l \"\$1\" | grep -Eq 'META-INF/[^/]+\\.SF'" _ "$APK"
check "AC-178: v1 scheme verifies true" \
  grep -q 'Verified using v1 scheme (JAR signing): true' <<< "$APKSIGNER_OUT"
check "AC-179: v2 scheme verifies true" \
  grep -q 'Verified using v2 scheme (APK Signature Scheme v2): true' <<< "$APKSIGNER_OUT"
check "AC-180: v3 scheme verifies true" \
  grep -q 'Verified using v3 scheme (APK Signature Scheme v3): true' <<< "$APKSIGNER_OUT"

if [ "${SKIP_CERT_CHECK:-0}" != "1" ]; then
  check "AC-181: pinned signer certificate SHA-256" \
    grep -q "Signer #1 certificate SHA-256 digest: $EXPECTED_CERT" <<< "$APKSIGNER_OUT"
else
  printf 'SKIP  AC-181 pinned certificate check (ephemeral CI signing key)\n'
fi

BADGING="$("$AAPT" dump badging "$APK")"
check "versionName=$EXPECTED_VERSION" grep -q "versionName='$EXPECTED_VERSION'" <<< "$BADGING"
check "versionCode=$EXPECTED_CODE" grep -q "versionCode='$EXPECTED_CODE'" <<< "$BADGING"
check "AC-49: no INTERNET permission" \
  bash -c "! \"\$1\" dump permissions \"\$2\" | grep -q 'android.permission.INTERNET'" _ "$AAPT" "$APK"

NOTICE_APK="$(unzip -p "$APK" assets/THIRD_PARTY_NOTICES.md | sha256sum | awk '{print $1}')"
NOTICE_DOC="$(sha256sum "$ROOT/docs/THIRD_PARTY_NOTICES.md" | awk '{print $1}')"
check "DC-11: third-party notices parity" test "$NOTICE_APK" = "$NOTICE_DOC"

printf 'APK SHA-256: %s\n' "$(sha256sum "$APK" | awk '{print $1}')"
printf 'SIGNING GATE: PASS\n'
