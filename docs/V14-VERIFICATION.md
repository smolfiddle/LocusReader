# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 41, D1–D371, 0 OPEN, 1002 ACs (`spec/spec.md` SHA-256 `11dfe461c10d879ad499623ca73a561e935c39ac9369a2d467d49946171e0c3d`).
Baseline pin: v1.4.2 commit `354fe58`, FROZEN revision 40, 964 ACs, APK SHA-256 `0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48`. State: patch release v1.4.3 under D370 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.3.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 133 tests (125 prior plus 8 v1.4.3 tests in `test/v143_features_test.dart`) |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` | PASS 45 tests (44 prior plus 1 v1.4.3 test in `V14FeaturesTest.kt`); Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 1002 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.4.3 EXPECTED_CODE=10 bash tool/verify-release-signing.sh` | PASS, 78810477 bytes, SHA-256 `7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c`, versionName 1.4.3, versionCode 10, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.4.3/locus-reader-1.4.3.apk` |

## Implemented and test-verified behavior

- Pinned folders full-width Picker home button bar and list, Locations pinned section removed, Settings pinned management retained (D364).
- Offstage Picker session preservation returns to exact folder or pinned folder after Reader close, relaunch starts home, offstage PopScope guarded from Reader back (D365).
- Live persisted serif text size 10 to 48, line spacing 1.0 to 2.4, text side padding 16 to 48dp default 24dp with steppers, numeric entry dialogs, appearance bridge methods, and EPUB padding application (D366).
- Shared ReaderModeSelector between toolbar mode sheet and Reader settings with matching labels, icons, and checked state (D367).
- Persistent bottom progress strip, restored toolbar Table of contents / Bookmark / Highlight buttons, removed transient loading progress bar, removed Reader settings secondary actions (D368).
- Single in-flight priority vertical continuous image loader with desired entry protection, stale response discard, failure guard, and white Horizontal image page background (D369).

## API 36 emulator receipts

- Emulator `Medium_Phone_API_36.1`, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward.
- Picker home showed full-width Browse files and Pinned folders bars. Opening Pinned folders showed the empty state with no pinned entries.
- LongComic 30-page CBZ opened in Vertical mode. Five rapid swipes landed on Page 14 and 15 at 47 percent with both images loaded and no stuck spinner. Progress strip stayed visible at the bottom.
- Switching mode through the toolbar Reading mode sheet to Horizontal displayed the white reading page background, restored top toolbar actions, and bottom progress.
- Back from LongComic returned to the Download folder listing ColorComic.cbz and LongComic.cbz with breadcrumb Download, not the home screen.
- Tearmoon EPUB Reader settings showed Serif text size 16, Line spacing 1.55, Text side padding 24dp. Tapping the three increase buttons updated live to 18, 1.65, and 28dp. Tapping Serif text size opened the numeric entry dialog with value 18, range hint 10 to 48, Cancel entry, and Save entry.
- Earlier v1.4.0, v1.4.1, and v1.4.2 emulator receipts remain recorded in release evidence, including Dark chrome, Tearmoon drag-scroll and exact restore, CBZ cover and reopen across relaunch, pinned folder real-name operations, Settings controls, export redaction, confirm bar, diagnostic log, and cleared recents.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.3. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.3.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
