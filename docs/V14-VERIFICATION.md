# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 39, D1–D354, 0 OPEN, 928 ACs (`spec/spec.md` SHA-256 `a4df36edb13eb8528bd5ffbf43887d537c43aec22d12da42735c879b9f2ef29c`).
Baseline pin: v1.3.0 commit `13d4d5b`, FROZEN revision 36, 698 ACs. State: patched release v1.4.1 under D354 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.1.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 111 tests (94 baseline plus 17 v1.4 tests in `test/v14_features_test.dart`) |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` | PASS 42 tests (40 baseline plus 2 v1.4 tests in `V14FeaturesTest.kt`); Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 928 ACs accounted |
| Cold review | `spec/review-findings-v14.md` | READY TO FREEZE, no blockers or majors |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.4.1 EXPECTED_CODE=8 bash tool/verify-release-signing.sh` | PASS, 78,745,161 bytes, SHA-256 `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7`, versionName 1.4.1, versionCode 8, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.4.1/locus-reader-1.4.1.apk` |

## Implemented and test-verified behavior

- Two global reading modes Tap and Scroll/Swipe, Scroll/Swipe first-launch default, global persistence across the bridge, toolbar and Reader settings switching (D323, D341).
- Tap mode paged prefetch cache of previous/current/next decoded pages, in-memory only, three-entry bound, cached edge-tap swaps without bridge fetch, quiet slide and disabled-animation instant swap (D325, D340).
- Scroll/Swipe continuous vertical list for paged and flowing text formats, horizontal swipe page turns, lazy page loading, and continuous EPUB chapter scroll (D324).
- EPUB native view reading mode, eager gesture recognizer, touch-action per mode, cover drag-scroll support, screenful snap in Tap mode, horizontal swipe screenful advance, and startup sentinel report (D326, D341, D344).
- Dark Platinum tokens `#121212` chrome, `#161514` page, `#4E667A` track, `#E6EDF2` chrome text, `#ECEAE4` page text, retained `#0A246A` to `#153A63` header, theme label Dark Platinum, and warning-free contrast tests (D328, D351).
- Full-bleed Reader layout, removal of permanent Page zoom overlay, Reader settings zoom controls, 48dp square Reset zoom above 1x, and empty-state bokeh removal (D327, D329, D330).
- Shared 48dp square bevel icon buttons, square bevel Format handler switches with visible ON/OFF, three square bevel Reading theme tiles, beveled Session cache cap radios, full-width Settings actions, two-segment confirm cancel bars, and full-width informational close bars (D331, D332, D333, D335, D342, D348).
- Pinned folders metadata list with real names, per-row pin controls, unpin semantics, one Pinned folders list in Locations and Settings, `pinned_folders` library.db v4 migration, export omission, and frozen `docs/V14-INTERFACES.md` (D334, D343, D344, D345, D346, D347).
- About, Privacy, Diagnostics subsections with versionName/versionCode from `appVersion`, license and notices copy, offline privacy facts, and local log viewer (D336).
- Image-folder HEIC/HEIF recognition in directory classification and `ImageFolderRenderer`, with direct and SAF image-folder open and cover paths unchanged (D337).
- Dynamic-type 3x checks for Settings and Reader toolbar with zero overflow exceptions.

## Open loops

- v1.4.1 was released under D354 with phone acceptance, corpus rerun, and 8 device flows recorded as open loops.
- API 36 emulator receipts for v1.4.0 and v1.4.1 cover Dark Platinum, Tearmoon cover drag scroll, Scroll/Swipe and Tap modes, center tap, Reader settings, image folder open and page turn, first-image recent cover, pinned folder real name pin and unpin, Settings format switches and theme tiles, About and privacy version 1.4.1 build 8, export redaction and pinned omission, diagnostic log, confirm bar cancel and confirm, cleared recents empty state, recents image-folder direct open, and inert Tap-mode EPUB vertical drag. Emulator screenshots and notes are in release evidence.
- Physical Tecno Spark 30C acceptance remains pending.
- Two constrained API 36 emulator smoke attempts were aborted: the first after host OOM, the second after the low-memory single-core AVD raised a system not-responding dialog before the app could launch. The emulator and Gradle daemons are stopped and no emulator receipts are claimed for v1.4; automated Flutter and JVM receipts above and the signed candidate signing gate are the current evidence.
- Live Tier 3 provider tests and human acceptance signature remain open.
