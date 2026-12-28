# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 42, D1–D377, 0 OPEN, 1021 ACs (`spec/spec.md` SHA-256 `bb7d2cb3b5b5188cfa1bf2256a6c464c35a75c5ed3b03c6233f9123ba3ff7184`).
Baseline pin: v1.4.3 commit `ec8861a`, FROZEN revision 41, 1002 ACs, APK SHA-256 `7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c`. State: patch release v1.4.4 under D376 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.4.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates, including Flutter and JVM test execution with Gradle daemon stopped |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 137 tests (133 prior, 1 updated v1.4.3 progress expectation, plus 4 v1.4.4 tests in `test/v144_features_test.dart`) |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` then `./gradlew --stop` | PASS 46 tests (45 prior plus 1 v1.4.4 cover target test in `V14FeaturesTest.kt`); Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 1021 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.4.4 EXPECTED_CODE=11 bash tool/verify-release-signing.sh` | PASS, 79021582 bytes, SHA-256 `f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049`, versionName 1.4.4, versionCode 11, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.4.4/locus-reader-1.4.4.apk` |

## Implemented and test-verified behavior

- Picker home shows a full-width Clear recent books action below Recently read when recents exist, opens the same confirm/cancel dialog copy as Settings, preserves recents on cancel, clears entries and in-memory covers on confirm, hides on empty home, and keeps the Settings action (D372).
- Reader bottom progress scrubber is rendered only while the Reader toolbar is visible and is absent from paint, semantics, and pointer handling while hidden; text and continuous list bottom padding uses gesture inset plus 16dp and no transient loading progress bar appears (D373).
- Final transparent Platinum logo stored as RGBA PNG at `assets/logo.png` and `docs/images/locus-logo.png`; Android launcher `ic_launcher.png` replaced at mdpi through xxxhdpi with expected 48/72/96/144/192 px dimensions and alpha intact (D374).
- Archive and EPUB cover decode runs inline on the plugin worker with a 384 px bounded target under the 2048 px ceiling, no nested per-call executor or single-slot rejection, a 5000 ms Flutter cover envelope, and up to two transient retry attempts (D375).
- v1.4.3 behavior remains in force: pinned folders home bar, offstage Picker return to folder, live typography and side padding, unified ReaderModeSelector, restored toolbar actions, single in-flight vertical image loader, and white Horizontal image pages (D364–D369).

## API 36 emulator receipts

- Emulator `Medium_Phone_API_36.1`, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward, with host memory verified.
- Picker home showed in-memory cover thumbnails for CBZ and EPUB Recently read rows after the inline 384 px cover decode change, alongside the full-width Browse files, Pinned folders, and Clear recent books actions.
- Tapping Clear recent books opened the Clear recent books dialog with the Settings description and Cancel clearing recent books and Confirm clear recent books buttons. Cancel preserved recents and covers. Confirm cleared entries and returned to the Nothing open yet empty state with Clear recent books absent.
- Clean Reader view with the toolbar hidden exposed Show reader controls without any Reading progress semantics. Center tap showed the toolbar and the bottom progress scrubber returned.
- Opening LongComic from the Download folder and pressing Back returned to Download with breadcrumb, and Locations and Settings screens rendered cleanly.
- Reader settings showed Serif text size, Line spacing, and Text side padding controls; Reader toolbar showed the restored Table of contents, Bookmark, and Highlight and note actions.
- Fresh screenshots were captured at 1080 x 2400 and resized for `docs/images/v14-home.png`, `v14-locations.png`, `v14-folder.png`, `v14-settings.png`, `v14-reader-toolbar.png`, and `v14-reader-settings.png`.
- Earlier v1.4.0, v1.4.1, v1.4.2, and v1.4.3 emulator receipts remain recorded in prior release evidence, including Dark chrome, Tearmoon drag-scroll and exact restore, CBZ cover and reopen across relaunch, pinned folder real-name operations, Settings controls, export redaction, confirm bar, diagnostic log, fast Vertical scroll, white Horizontal background, folder return, mode selector, persistent progress, and live typography.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.4. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.4.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
