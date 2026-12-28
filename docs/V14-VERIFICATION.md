# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 40, D1–D363, 0 OPEN, 964 ACs (`spec/spec.md` SHA-256 `414d00e564aab07131d1186cb9f72f1dbccb205cd5ec9efe29f9305a805f647b`).
Baseline pin: v1.4.1 commit `faa71e2`, FROZEN revision 39, 928 ACs, APK SHA-256 `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7`. State: patch release v1.4.2 under D361 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.2.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 125 tests (111 prior plus 14 v1.4.2 tests in `test/v142_features_test.dart`) |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` | PASS 44 tests (42 prior plus 2 v1.4.2 tests in `V14FeaturesTest.kt`); Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 964 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.4.2 EXPECTED_CODE=9 bash tool/verify-release-signing.sh` | PASS, 78744943 bytes, SHA-256 `0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48`, versionName 1.4.2, versionCode 9, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.4.2/locus-reader-1.4.2.apk` |

## Implemented and test-verified behavior

- Horizontal and Vertical reading modes, Vertical default, legacy tap/scrollSwipe mapping, Vertical edge-tap disable, center-tap toolbar toggle, horizontal-swipe turns, touch-slop tap suppression, and natural vertical scroll direction (D355).
- Complete removal of horizontal slide, drag-follow, snap, and smooth screenful animations across every format with vertical scroll and toolbar fades retained (D356).
- Reader toolbar second row full-width progress scrubber with compact percentage badge and Table of contents, Bookmark, and Highlight and note moved to Reader settings (D357).
- Picker close awaits platform close before rebuild, persistable single-document VIEW grants persist, non-persisted grants revoke on close, recents rows carry accessible, inaccessible rows show visible Re-pick and skip cover decode, 1500 ms Flutter cover envelope around 250 ms Android decode with two-attempt retry and archive cache cleanup (D358).
- Exact reading position flush on close, back, pause, inactive, and detach; page restore for paged formats, fine CFI restore for EPUB, continuous `@fraction` locator suffix storage and restore with pageForLocator suffix stripping and openResult suffix preservation (D359).
- Theme name Dark across UI, TalkBack, spec, decisions, tests, docs, and historical notes with unchanged palette tokens (D360, D363).
- All previously verified v1.4 features remain: prefetch cache, full-bleed layout, square bevel controls, equal theme tiles, pinned folders v4, About/privacy/diagnostics, image folder HEIC/HEIF, export redaction.

## API 36 emulator receipts

- Emulator `Medium_Phone_API_36.1`, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward.
- Legacy saved tap preference opened ColorComic.cbz as Horizontal.
- Horizontal mode: vertical drag stayed on Page 1 at 17 percent, right edge tap advanced instantly to Page 2 at 33 percent.
- Vertical mode CBZ: right edge tap stayed at page 1. Swipe up advanced to 15 percent, swipe down moved back to 4 percent. Reopen restored 4 percent. Force-stop and relaunch reopened ColorComic from Recently read at 4 percent and the recent row showed the red first-image cover thumbnail.
- Vertical mode EPUB Tearmoon: right edge tap stayed at chapter 5, 3 percent in chapter. Swipe up advanced to 23 percent, swipe down moved back to 7 percent. Back then reopen restored chapter 5 at 7 percent. Swipe up then Home and force-stop relaunch restored chapter 5 at 25 percent.
- Full-width progress scrubber drag jumped from Page 2 to Page 6.
- Reader settings sheet exposed Reading mode: Horizontal, Reading mode: Vertical, Table of contents, Add bookmark, and Highlight and note.
- Earlier v1.4.0 and v1.4.1 emulator receipts remain in release evidence: Dark chrome, Tearmoon drag scroll, image folder open and page turn, pinned folder real-name pin and unpin, format switches ON/OFF, theme switching, About/Privacy/Diagnostics, export redaction and pinned omission, confirm bar cancel and confirm, cleared recents empty state, direct image-folder recents reopen, and inert Horizontal-mode EPUB vertical drag.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.2. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.2.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
