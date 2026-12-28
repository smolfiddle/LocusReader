# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 44, D1–D380, 0 OPEN, 1032 ACs (`spec/spec.md` SHA-256 `92d01696ed9c5627a6da64f4339cc3e1da48936d149f8de88f99ef4abf1e5ce9`).
Baseline pin: v1.4.4 commit `adfd768`, FROZEN revision 42, 1021 ACs, APK SHA-256 `f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049`, package `dev.jjjarder.locusreader`. State: maintenance release v1.4.5 under D379 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.5.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates, including Flutter and JVM test execution with Gradle daemon stopped |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 137 tests |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` then `./gradlew --stop` | PASS 46 tests; Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 1032 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.4.5 EXPECTED_CODE=12 bash tool/verify-release-signing.sh` | PASS, 79021576 bytes, SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`, versionName 1.4.5, versionCode 12, package `dev.smolfiddle.locusreader`, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.4.5/locus-reader-1.4.5.apk` |

## Implemented and test-verified behavior

- v1.4.5 maintenance package identity rename to `dev.smolfiddle.locusreader` across applicationId, namespace, Kotlin packages and imports, JNI shim class and native symbol names, ProGuard keep rules, license notice, tooling, documentation, and spec DC-1 while the Dart package name remains `locus_reader`; no reading behavior changes and the APK installs alongside v1.4.4 because the application ID changed (D378) (D379) (D380).
- v1.4.4 behavior remains in force: Picker home Clear recent books action below Recently read with the Settings confirm dialog copy, Reader bottom progress scrubber shown only while the toolbar is visible with gesture inset plus 16dp text/list bottom padding, final transparent Platinum logo and Android launcher icons, and reliable inline 384 px Recently read cover decode with a 5000 ms Flutter envelope (D372–D375).
- v1.4.3 behavior remains in force: pinned folders home bar, offstage Picker return to folder, live typography and side padding, unified ReaderModeSelector, restored toolbar actions, single in-flight vertical image loader, and white Horizontal image pages (D364–D369).

## API 36 emulator receipts

- Emulator `Medium_Phone_API_36.1`, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward, with host memory verified.
- Installed the signed v1.4.5 release APK as package `dev.smolfiddle.locusreader` on the fresh emulator. `adb shell pm list packages` confirmed the new package ID, and launching `dev.smolfiddle.locusreader/.MainActivity` showed a working first-run Picker home with `A quiet place to read`, Browse files and folders, Open pinned folders, and Nothing open yet. Screenshot saved in release evidence as `v145-release-launch.png`.
- Earlier v1.4.4 emulator receipts remain recorded for home covers, Clear recent books cancel and confirm, hidden and visible progress, clean Reader, Locations, Download folder, Settings, Reader settings, and refreshed docs screenshots.
- Earlier v1.4.0, v1.4.1, v1.4.2, and v1.4.3 emulator receipts remain recorded in prior release evidence.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.5. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.5.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
