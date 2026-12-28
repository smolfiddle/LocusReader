# Locus Reader v1.5.1 Verification

Date: 2026-12-28. Contract: FROZEN revision 47, D1–D391, 0 OPEN, 1097 ACs (`spec/spec.md` SHA-256 `866e221ee381a5a69444e8bd8ed56784c5814f4be5409e10e3adaa206d1c46d8`).
Baseline pin: v1.5.0 commit `9640154`, FROZEN revision 45, 1076 ACs, APK SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`. State: patch release v1.5.1 under D390 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.1.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates, including Flutter and JVM test execution with Gradle daemon stopped |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 154 tests |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` then `./gradlew --stop` | PASS 48 tests including V15FeaturesTest sub-1 bounded ceiling; Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and pruning target |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 1097 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.5.1 EXPECTED_CODE=14 bash tool/verify-release-signing.sh` | PASS, 79201653 bytes, SHA-256 `c92d33abc355cbe193a657017a341958e54ca61dc18061fb9595fbd43b6e6df0`, versionName 1.5.1, versionCode 14, package `dev.smolfiddle.locusreader`, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.5.1/locus-reader-1.5.1.apk` |

## Implemented and test-verified behavior

- GET_PAGE Base64-bounds only image payloads through a bounded render loop with sub-1 scale ceilings and the PDF 1.5x default scale, returns text and HTML payloads unchanged, and maps PAYLOAD_TOO_LARGE to Reload rather than Re-pick (D389).
- Shared active EPUB document access is serialized across worker and WebView threads, plugin disposal is idempotent, and registered EPUB views are disposed (D389).
- Grid tiles open across their full tile area, external directory browser back reloads Locations, prior sessions retire atomically without revoking another session's transient VIEW grant, Clear recent books preserves pinned subfolder tree grants and legacy folder grants, and the continuous text status-bar gutter stays outside the scroll view (D389).
- All v1.5.0 behavior remains in force: List/Grid views with persisted sorting, Recently read toggle and home Clear recent books conditions, Light retro Platinum default, Reader text top inset, 512 KiB inline Base64 ceiling, and the v1.5 audit hardening (D381–D386).
- v1.5.1 is versionName 1.5.1 and versionCode 14 with the pinned D314 certificate and updates v1.5.0 in place (D390).
- Baseline pin records v1.5.0 commit 9640154, revision 45, 1076 ACs, and APK SHA-256 2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b (D391).

## API 36 emulator receipts

- Emulator Medium_Phone_API_36.1, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward, with host memory verified.
- Installed signed v1.5.1 APK in place over v1.5.0 and verified package `dev.smolfiddle.locusreader`, versionName 1.5.1, versionCode 14.
- Opened Tearmoon EPUB from Recently read with no error card and no Re-pick prompt. Chapter 1 text rendered in Vertical mode. Earlier same-code D389 emulator checks also verified Horizontal edge tap, center tap toolbar, and Vertical scrolling.
- Opened Ch 2 CBZ from Recently read and verified pages 1 and 2 rendered with no spinner-only gaps or PAYLOAD_TOO_LARGE error. Earlier same-code D389 emulator checks also verified Ch 1 CBZ, Ch 2 first page, Note TXT top gutter, Bofuri EPUB cover and illustration scroll, Arc Upheaval PDF pages 1 and 2, and Grid tile edge tap opening Arc Upheaval.
- Selected test corpus files were staged from /home/jjjarder/Desktop/LN-MANGA_ETC to /sdcard/LN-MANGA_ETC on the emulator.
- Earlier v1.5.0 and v1.4.x emulator receipts remain recorded in prior release evidence.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun for v1.5.1. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun for v1.5.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
