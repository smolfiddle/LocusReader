#!/usr/bin/env bash
# D49 / AC-83 / AC-84 / AC-101 / AC-102: local analysis, test, secret, and spec gates.
# D69: verification only; never publishes, deploys, or releases.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

TAM_SCRIPTS="${TAM_SCRIPTS:-/home/jjjarder/.agents/skills/the-artifact-method/scripts}"

# This host's default java-21 is a JRE without javac; Flutter's JDK 17 has it.
if [ -z "${JAVA_HOME:-}" ] && [ -x /home/jjjarder/java/jdk-17.0.19+10/bin/javac ]; then
  export JAVA_HOME=/home/jjjarder/java/jdk-17.0.19+10
fi

passed=0

run_step() {
  local label="$1"
  shift
  printf '\n==> %s\n' "$label"
  if "$@"; then
    printf 'PASS  %s\n' "$label"
    passed=$((passed + 1))
  else
    local rc=$?
    printf 'FAIL  %s (exit %d)\n' "$label" "$rc" >&2
    printf '\nSWEEP: FAIL at %s (exit %d)\n' "$label" "$rc" >&2
    exit "$rc"
  fi
}

run_step "dart format" dart format --output=none --set-exit-if-changed lib test
run_step "flutter analyze" flutter analyze
run_step "flutter test" flutter test
android_unit_tests() {
  (cd android && ./gradlew testDebugUnitTest --stop)
}

run_step "android unit tests" android_unit_tests
run_step "secret audit" python3 tool/secret_audit.py

if [ -f "$TAM_SCRIPTS/verify-spec-outputs.sh" ] && [ -f "$TAM_SCRIPTS/spec-diff.py" ]; then
  run_step "verify-spec-outputs.sh" bash "$TAM_SCRIPTS/verify-spec-outputs.sh" spec
  run_step "spec-diff.py" python3 "$TAM_SCRIPTS/spec-diff.py" spec --snapshot spec/freeze-snapshot.json
else
  printf '\nSKIP  structural spec checks (TAM scripts unavailable at %s)\n' "$TAM_SCRIPTS"
fi

printf '\nSWEEP: PASS (%d gates)\n' "$passed"
