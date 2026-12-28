# Locus Reader v1.4.5 Release Notes

Locus Reader 1.4.5 is a small maintenance release with package housekeeping fixes and matching documentation updates. There are no new reading features and no changes to reading, library, file access, or storage behavior.

## Fixes in 1.4.5

- **Android package identifier.** The Android application ID and namespace are now `dev.smolfiddle.locusreader`. The Dart package name remains `locus_reader`. Because the application ID changed, v1.4.5 installs as a separate app alongside v1.4.4 instead of updating it in place.
- **Notices and tooling.** The bundled license notice, repository scripts, and build rules now reference the updated package identifier.
- **Documentation.** The specification, architecture notes, and README were updated to match the new package identifier.

## Build and emulator verification

- Cleared the full 14-gate sweep with 137 Flutter tests and 46 JVM tests, zero analyzer issues, and zero secret findings.
- Built the signed release APK for versionName 1.4.5 and versionCode 12 with the pinned D314 certificate and no INTERNET permission.
- Confirmed the packaged APK reports application ID `dev.smolfiddle.locusreader` and launches in the API 36 emulator as a clean first-run Picker home.
- Earlier v1.4.4 emulator receipts for the reading, Picker, settings, logo, progress, and cover behavior remain valid because v1.4.5 is a package maintenance release.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 44, D1 to D380, 0 OPEN, 1032 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 137 Flutter tests, 46 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 1032 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.5 EXPECTED_CODE=12 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.5, versionCode 12, 79021576 bytes, SHA-256 33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48.
- Oracle release authorization D379.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- The full 39-file real browsing corpus gate was not rerun for v1.4.5. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun for v1.4.5.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
