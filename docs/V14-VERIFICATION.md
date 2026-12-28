# Locus Reader v1.4 Verification

Date: 2026-12-28. Contract: FROZEN revision 45, D1–D388, 0 OPEN, 1076 ACs (`spec/spec.md` SHA-256 `31a8a882c906ecb71d8ab007f440dd5e6fc5233e43ba3559f8447cb639ff812a`).
Baseline pin: v1.4.5 commit `4ad1bdd`, FROZEN revision 44, 1032 ACs, APK SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`. State: feature release v1.5.0 under D387 at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.0.

## Automated receipts

| Check | Command | Result |
|---|---|---|
| 14-gate sweep | `bash tool/sweep.sh` | PASS 14 gates, including Flutter and JVM test execution with Gradle daemon stopped |
| Dart format | `dart format --output=none --set-exit-if-changed lib test` | PASS |
| Flutter analyzer | `flutter analyze` | No issues found |
| Flutter tests | `flutter test` | PASS 152 tests |
| JVM unit tests | `cd android && ./gradlew testDebugUnitTest` then `./gradlew --stop` | PASS 47 tests including V15FeaturesTest; Gradle daemon stopped |
| Secret audit | `python3 tool/secret_audit.py` | PASS 0 findings |
| Spec structure | `bash verify-spec-outputs.sh spec --strict-new-ac` | PASS, warnings only delegated count and D349 pruning waiver |
| Spec diff | `python3 spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS 0 failures, 0 warnings |
| AC coverage | `python3 ac-runner.py coverage spec` | PASS 1076 ACs accounted |
| Signed release APK | `flutter build apk --release` with D314 env; `EXPECTED_VERSION=1.5.0 EXPECTED_CODE=13 bash tool/verify-release-signing.sh` | PASS, 79201650 bytes, SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`, versionName 1.5.0, versionCode 13, package `dev.smolfiddle.locusreader`, v1/v2/v3, pinned D314 cert, no INTERNET, notices parity; local artifact at `../release/v1.5.0/locus-reader-1.5.0.apk` |

## Implemented and test-verified behavior

- File picker folder views offer List and Grid modes plus Sort and view controls for Name, Type, Size, Last Modified, Ascending/Descending, and Folder First. Defaults are List, Name ascending, and Folder First on, and preferences persist across restarts in library.db with optional BrowserEntry mtime (D381).
- Settings area 5 is Recently read with a Show recently read bevel switch default ON. Disabling hides the home Recently read heading, empty state, and rows and stops new books from appearing in Recently read while preserving history and progress metadata. Home Clear recent books is visible when Recently read is enabled or history exists and hidden only when disabled with no history (D382).
- Light retro Platinum is the default theme for new and unset preferences. Stored Dark, Light, and Sepia choices persist, native EPUB fallbacks use Light, and Android launch/night splash resources use Light colors while Dark tokens remain unchanged (D383).
- Reader text pages, continuous vertical text lists, and the native Android EPUB WebView use top padding equal to the top system inset plus 16dp. Image formats remain full-bleed and text/list bottom padding stays gesture inset plus 16dp (D384).
- Inline Base64 payload safe ceiling is 512 KiB raw across Dart and Kotlin, GET_PAGE uses the bounded render loop, and oversized chapter HTML or images remain off-channel (D385).
- Audit hardening covers directory VIEW intent routing, SAF tree-root image folder grants, books.folder_grant persistence, previous-session closure on open, persisted grant release on Clear recent books, result-Intent write-flag masking, redacted LogBuffer records, active EPUB document reuse, deflate oversize early abort, synchronized resolver creation, append-lock coverage, 192px text scaling, image-folder dotfile filtering and r-only ComicInfo reads, cache/session.db no-copy gate path, scrubber announcement clamping, surrogate-safe chapter search, stateful dialog disposal, and nested sheet depth tracking (D386).
- v1.4.4 and v1.4.5 behavior remains in force: Clear recent books confirm/cancel copy, toolbar-coupled progress visibility, Platinum logo and launcher icons, reliable 384px cover decode, package dev.smolfiddle.locusreader, and all earlier reading mode and file manager contracts.

## API 36 emulator receipts

- Emulator `Medium_Phone_API_36.1`, 1536 MB RAM, 2 cores, swiftshader_indirect, no snapshot. Emulator and Gradle daemons stopped afterward, with host memory verified.
- Installed signed v1.5.0 APK over v1.4.5. Launch showed Light retro Platinum chrome with the ice accent and home clear recent books visible.
- Opened LocusCorpus in the file manager. Verified File view List and Grid controls, Sort & view button, current summary Name ascending folders first, and sort sheet options Sort by Name, Type, Size, Last modified, Ascending, Descending, and Folder first.
- Opened Note.txt and Tearmoon EPUB. Reading text cleared the status bar with visible top spacing. Center tap showed the Reader toolbar and progress scrubber.
- Settings showed Reading theme with Light selected and area 5 Recently read with Show recently read switch. Disabling it hid the home Recently read heading and rows while Clear recent books stayed visible because history existed.
- Captured refreshed docs screenshots v15-home.png, v15-files-list.png, v15-files-grid.png, v15-sort-sheet.png, v15-reader.png, v15-reader-toolbar.png, v15-settings.png, and v15-settings-recent.png.
- Earlier v1.4.0 through v1.4.5 emulator receipts remain recorded in prior release evidence.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.5.0. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.5.0.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
