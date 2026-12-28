# Locus Reader v1.4.2 Release Notes

Locus Reader 1.4.2 is a patch release that smooths reading interactions, removes page slide animations, makes the progress scrubber usable, hardens Recently read for CBZ files, restores exact reading positions, and renames the dark theme to simply Dark.

## Changes in 1.4.2

- Reading modes are now Horizontal (formerly Tap) and Vertical (formerly Scroll/Swipe), with Vertical as the default. Legacy saved preferences migrate automatically.
- Vertical mode disables left and right edge-tap page turns. Center tap still toggles the toolbar and horizontal swipe still turns pages. Horizontal mode keeps edge-tap and horizontal-swipe turns, while vertical drags are inert and touch-slop guards stop drags from firing taps.
- All horizontal slide animations are removed. Edge taps, horizontal swipes, and screenful turns swap or jump instantly for EPUB, PDF, CBZ, CBR, image folders, TXT, HTML, and Markdown. Vertical scrolling and toolbar fades remain.
- Vertical scrolling follows the finger naturally. Drag down moves back and drag up moves forward.
- The Reader toolbar progress scrubber now spans the full toolbar row with a compact percentage badge. Table of contents, Bookmark, and Highlight and note moved to the Reader settings sheet. The toolbar keeps its 120dp two-row height.
- Recently read reliability: closing awaits platform session close before Picker rebuilds, persistable single-document read grants are kept where Android allows, non-persisted grants revoke on close, inaccessible recent rows show a visible Re-pick file button, and inaccessible rows skip cover decode.
- CBZ and cover reliability: the Flutter cover envelope is 1500 ms around the 250 ms Android decode, transient failures retry up to two attempts, archive cache entries close after each cover read, and direct-storage CBZ rows reopen with covers across close and relaunch while All Files Access is held.
- Exact reading position restore: close, system back, and app pause flush pending progress before session close. Paged formats restore the saved page, EPUB restores the saved fine CFI scroll, and continuous vertical lists restore page plus within-page offset through an @fraction locator suffix.
- The theme name Dark replaces every legacy two-word mention across UI, TalkBack, spec, decisions, tests, docs, and older release notes. Palette tokens and contrast are unchanged.

## Emulator verification on API 36

- Legacy saved tap preference loaded as Horizontal.
- Vertical mode edge tap stayed at page 1 while swipe up advanced and swipe down moved back for CBZ and EPUB.
- Horizontal mode vertical drag did not page, and edge tap advanced instantly.
- The full-width progress scrubber dragged to Page 6.
- ColorComic.cbz opened from Internal storage, showed its first-image cover in Recently read, restored 4 percent after close, and reopened after force-stop and relaunch.
- Tearmoon EPUB restored chapter 5 at 7 percent in the chapter after back, and at 25 percent after Home and force-stop relaunch.
- Reader settings showed Horizontal and Vertical mode controls plus Table of contents, Add bookmark, and Highlight and note actions.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. Upgrading from v1.4.1 works in place.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 40, D1 to D363, 0 OPEN, 964 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 125 Flutter tests, 44 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 964 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.2 EXPECTED_CODE=9 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.2, versionCode 9, 78744943 bytes, SHA-256 0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48.
- Oracle release authorization D361.

## Open loops

- Physical Tecno Spark 30C acceptance for v1.4.2 remains pending, including OEM All files access and real-device feel.
- The full 39-file real browsing corpus gate was not rerun on v1.4.2. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun on v1.4.2.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
