# Locus Reader v1.5.3 Release Notes

Locus Reader 1.5.3 is a contract-maintenance patch release. The specification contract migrates to ruleset 2 under D400. The Android app behavior, reading surfaces, and local-only privacy posture are unchanged from 1.5.2.

## Changes in 1.5.3

- **Ruleset-2 contract migration.** `spec/spec.md` is FROZEN revision 51 with `Spec ruleset: 2`, D1 to D400, 0 OPEN, and 1131 single-claim acceptance criteria. The legacy revision 50 contract (`be03e012bfac6462c6439843e63ce71fcc754c696716a39be8ff7fa627224121`) migrates with per-decision classification and claim mapping in `spec/ruleset2-migration.json`.
- **Logical contract verification.** The migrated contract validates through `spec-logical.py validate --spec-dir spec` with canonical ruleset-2 contract hash `a38fb8a8d6613b41bf0c53560b5e42d6b0e16431ec7c6807428d46eef74d6b19`. The specification SHA-256 is `a7c6c3cf3a0951ea7b8855a9c8123a3b6aef4bf14b90afe96ced158453099936`.
- **Release gates follow the ruleset.** The sweep uses the ruleset-2 logical validator for the contract gate. AC-1131 is mapped in the acceptance flow manifest so coverage accounts for all 1131 acceptance criteria.
- **No app behavior changes.** Release packaging keeps compressed legacy JNI libraries from D399, the pinned D314 signing certificate, and the no-`INTERNET` permission posture.

## Upgrade

- Version: 1.5.3, versionCode 16, package dev.smolfiddle.locusreader.
- Updates v1.5.2 in place with the same pinned D314 signing certificate.
- Requires Android 11 or newer.

## Verification

- Contract: FROZEN revision 51, D1 to D400, 0 OPEN, 1131 acceptance criteria.
- Contract hashes: spec SHA-256 a7c6c3cf3a0951ea7b8855a9c8123a3b6aef4bf14b90afe96ced158453099936, ruleset-2 contract hash a38fb8a8d6613b41bf0c53560b5e42d6b0e16431ec7c6807428d46eef74d6b19.
- Baseline pin: v1.5.2 commit cef3865, revision 50, 1130 ACs, APK SHA-256 f95636132073251f20cb512300f9e3d7d682ea6e0dc51356f389366632a53842.
- Local sweep: 14 gates PASS, 160 Flutter tests, 49 JVM unit tests, zero analyzer issues, zero secret findings.
- Spec gates: verify-spec-outputs.sh PASS, spec-logical.py validate PASS, coverage PASS for 1131 ACs.
- Signing gate: versionName 1.5.3, versionCode 16, v1 JAR, v2, v3, pinned certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea, no INTERNET permission, third-party notices parity.
- Release APK: 41851567 bytes, SHA-256 fbcce9ef05a873bd93080a81065435728be74008d2ee6f5d159a4ee20e89f4c5, 16 KB zip alignment verified, compressed legacy JNI packaging.
- No emulator or device flows were rerun for this contract-only release. The v1.5.2 emulator receipts remain historical evidence for unchanged app code.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- The full 39-file real browsing corpus gate was not rerun for v1.5.3. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped device flows were not rerun for v1.5.3.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
