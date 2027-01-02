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
  (
    cd android
    rc=0
    ./gradlew testDebugUnitTest || rc=$?
    ./gradlew --stop >/dev/null 2>&1 || true
    exit "$rc"
  )
}

run_step "android unit tests" android_unit_tests
run_step "secret audit" python3 tool/secret_audit.py

if [ -f "$TAM_SCRIPTS/verify-spec-outputs.sh" ] && [ -f "$TAM_SCRIPTS/spec-diff.py" ] && [ -f "$TAM_SCRIPTS/spec-logical.py" ]; then
  run_step "verify-spec-outputs.sh" bash "$TAM_SCRIPTS/verify-spec-outputs.sh" spec
  if grep -qE '^\|[[:space:]]*Spec ruleset[[:space:]]*\|[[:space:]]*2[[:space:]]*\|' spec/spec.md; then
    # D400: ruleset-2 contracts validate through the logical contract parser;
    # legacy snapshot diffing does not apply to the migrated contract.
    run_step "spec-logical.py validate" python3 "$TAM_SCRIPTS/spec-logical.py" validate --spec-dir spec
  else
    run_step "spec-diff.py" python3 "$TAM_SCRIPTS/spec-diff.py" spec --snapshot spec/freeze-snapshot.json
  fi
else
  printf '\nSKIP  structural spec checks (TAM scripts unavailable at %s)\n' "$TAM_SCRIPTS"
fi

# D222/AC-382..AC-401: deterministic v1.1 fixture generation and mechanical gates.
v11_fixtures() {
  local dir
  dir="$(mktemp -d)"
  python3 tool/fixtures.py "$dir" --all --check-golden --tier3 >/dev/null
  rm -rf "$dir"
}

run_step "deterministic v1.1 fixtures" v11_fixtures
run_step "corpus gate selftest" python3 tool/corpus_gate.py --selftest
run_step "no-copy gate selftest" python3 tool/no_copy_gate.py --selftest
run_step "grants gate" python3 tool/grants_gate.py
run_step "no-media gate" python3 tool/no_media_gate.py
run_step "receipt verifier selftest" python3 tool/verify-receipt.py selftest
run_step "gate receipts selftest" python3 tool/gate-receipts.py selftest

printf '\nSWEEP: PASS (%d gates)\n' "$passed"
