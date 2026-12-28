# Locus Reader v1.5.0 Release Notes

Locus Reader 1.5.0 is a feature and polish release. It adds file-picker List and Grid views with persistent sorting controls, a Recently read switch in Settings, retro Platinum Light as the default theme, and better top spacing for reading text. It also includes a broad reliability and security cleanup from the v1.5 audit.

## Highlights in 1.5.0

- **Retro Platinum Light by default.** New installations and users without a saved theme now open in the Light theme with Platinum silver chrome, white paper, the navy pinstripe header, and ice accent. Existing saved Dark, Light, and Sepia choices stay unchanged, Dark and Sepia remain selectable, and native EPUB fallbacks plus Android launch resources match the Light default.
- **File picker List and Grid views.** Folder views now offer List and Grid modes. Grid tiles keep labeled 48dp pin and open controls and adapt to screen width and large text.
- **File sorting that sticks.** Sort by Name, Type, Size, or Last Modified, choose Ascending or Descending, and toggle Folder First. Defaults are List, Name ascending, and Folder First on. Choices persist across folders and app restarts in library.db.
- **Recently read switch.** Settings area 5 is now Recently read with a Show recently read switch, enabled by default. Turning it off hides the home Recently read list and stops new books from being added to Recently read while preserving existing history and reading metadata. Turn it back on to show that history again.
- **Clear recent books on home.** The home Clear recent books action appears whenever Recently read is enabled or history exists. It is hidden only when Recently read is disabled with no history. Cancel and confirm dialog copy matches Settings, and Settings keeps its Clear and Export actions.
- **Comfortable text top spacing.** Reading text now clears the status bar and cutout with a 16dp top gutter on TXT, HTML, Markdown, and EPUB pages, including continuous scrolling and the native Android EPUB view. Image formats remain full-bleed.
- **Reliability and security cleanup.** Directory VIEW intents enter the file browser, SAF tree-root image folders resolve their grant, folder grants persist, prior sessions close on a new open, persisted single-document grants release on Clear recent books, EPUB deflate expansion aborts early on oversize streams, the active EPUB document is reused, inline Base64 payloads stay under a 512 KiB raw ceiling, and search, scrubber semantics, dialogs, diagnostics, and image-folder handling received targeted fixes.

## Emulator verification on API 36

- Installed the signed v1.5.0 APK over v1.4.5 and confirmed Light retro Platinum is active by default.
- Home showed recent Tearmoon and Note rows with Clear recent books visible.
- LocusCorpus folder view showed List and Grid controls, the Sort and view button, current summary Name ascending folders first, and the full sort sheet with Name, Type, Size, Last modified, Ascending, Descending, and Folder first choices.
- Note.txt opened with readable top spacing below the status bar. Center tap showed the toolbar and progress scrubber.
- Settings showed Light selected on the Reading theme area and the Show recently read switch in area 5. Turning the switch off hid the home Recently read list while Clear recent books stayed visible because history existed.
- Emulator and Gradle daemons stopped afterward, with host memory verified.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. v1.5.0 updates v1.4.5 in place.
- Four surfaces, six Settings areas, Platinum square bevel controls, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 45, D1 to D388, 0 OPEN, 1076 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 152 Flutter tests, 47 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 1076 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.5.0 EXPECTED_CODE=13 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.5.0, versionCode 13, 79201650 bytes, SHA-256 2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b.
- Oracle release authorization D387.

## Open loops

- Physical Tecno Spark 30C acceptance for v1.5.0 remains pending, including OEM All files access and real-device feel.
- The full 39-file real browsing corpus gate was not rerun for v1.5.0. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun for v1.5.0.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
