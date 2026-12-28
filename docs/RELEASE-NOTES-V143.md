# Locus Reader v1.4.3 Release Notes

Locus Reader 1.4.3 is a patch release that makes image scrolling in Vertical mode reliable, adds the Pinned folders home bar, returns to your folder after closing a book, makes typography and side padding live and configurable, unifies reading mode selection, and moves progress to a persistent bottom scrubber.

## Changes in 1.4.3

- **Reliable Vertical image scrolling.** Fast scrolling in Vertical mode for CBZ, CBR, PDF, and image folders now uses one in-flight bridge request, preloads two pages around the viewport center, protects visible cached pages from eviction, discards stale responses, and avoids retry loops. The existing spinner placeholder remains.
- **White Horizontal image pages.** Horizontal mode image formats now use a white reading page background so letterboxing and page changes flash white instead of charcoal black.
- **Pinned folders home bar.** Picker home has a full-width Pinned folders button bar under Browse files. It opens the pinned folders list with real names and unpin controls. Locations no longer shows a Pinned folders section. Settings area 1 keeps its management list.
- **Return to folder.** Closing a book or pressing Back from the Reader returns to the exact folder or pinned folder view you opened it from for the current app session. App relaunch still starts at home.
- **Live typography and side padding.** Serif text size (10 to 48), line spacing (1.0 to 2.4), and text side padding (16 to 48dp, default 24dp) update live in the open Reader settings sheet through steppers and direct numeric entry. Values persist globally and apply to EPUB, TXT, HTML, and Markdown while images stay full-bleed.
- **Unified reading mode selector.** The toolbar mode button now opens the same labeled square bevel Horizontal and Vertical selector used in Reader settings, with matching icons and selected state.
- **Persistent bottom progress.** The progress scrubber moved to a slim persistent bottom strip with percentage. Table of contents, Bookmark, and Highlight and note are restored to the top toolbar and removed from Reader settings. The temporary bottom loading progress bar during page changes is removed.

## Emulator verification on API 36

- Fast repeated swipes on a 30-page CBZ in Vertical mode settled on Page 14 and 15 at 47 percent with both pages loaded and no stuck spinner.
- Horizontal mode on the same CBZ displayed a white reading background with the restored toolbar buttons and bottom progress strip.
- Pressing Back from the reader returned to the Download folder showing the books instead of the home screen.
- The home screen showed the Pinned folders button bar and the pinned list empty state.
- The Reading mode sheet opened with Horizontal and Vertical choices and switching to Horizontal applied immediately.
- Tearmoon EPUB Reader settings showed Serif text size 16, Line spacing 1.55, and Text side padding 24dp. Steppers updated them live to 18, 1.65, and 28dp. Tapping the size value opened a numeric entry dialog with range hint and cancel and save controls.
- The bottom progress strip stayed visible with the toolbar hidden, and the toolbar showed the restored Table of contents, bookmark, and highlight buttons.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. Upgrading from v1.4.2 works in place.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 41, D1 to D371, 0 OPEN, 1002 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 133 Flutter tests, 45 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 1002 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.3 EXPECTED_CODE=10 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.3, versionCode 10, 78810477 bytes, SHA-256 7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c.
- Oracle release authorization D370.

## Open loops

- Physical Tecno Spark 30C acceptance for v1.4.3 remains pending, including OEM All files access and real-device feel.
- The full 39-file real browsing corpus gate was not rerun on v1.4.3. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun on v1.4.3.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
