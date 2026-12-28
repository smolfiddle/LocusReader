# Locus Reader v1.4.4 Release Notes

Locus Reader 1.4.4 is a patch release that adds Clear recent books to the Picker home screen, hides the reading progress bar while the reading toolbar is hidden, integrates the final Platinum logo and launcher icon, and makes Recently read covers load reliably on slow and memory-constrained devices.

## Changes in 1.4.4

- **Clear recent books on home.** When recents exist, Picker home shows a full-width Clear recent books action below Recently read. It uses the same confirm and cancel bar and dialog copy as Settings. Cancel keeps the entries and covers. Confirm clears entries and in-memory covers. The action is hidden on the empty home, and Settings keeps its existing clear action.
- **Hidden reading progress.** The bottom progress scrubber now appears only while the Reader toolbar is visible. While the toolbar is hidden, the scrubber is removed from paint, semantics, and pointer handling so reading stays uncluttered. Text and continuous list bottom padding returns to the bottom gesture inset plus 16dp. The transient loading progress bar remains removed.
- **Final Platinum logo.** The supplied transparent Platinum L logo with navy pinstripe edge inlay and ice-blue dot is bundled as assets/logo.png and docs/images/locus-logo.png. It replaces the default Flutter launcher icon at mdpi through xxxhdpi with transparent alpha preserved.
- **Reliable Recently read covers.** Archive and EPUB cover decoding now runs inline on the plugin worker with a 384 px bounded target under the 2048 px ceiling, avoiding nested per-call executors and single-slot rejection. The Flutter cover envelope is 5000 ms with up to two retry attempts on transient failure, so covers load reliably on slow devices.

## Emulator verification on API 36

- Picker home showed in-memory cover thumbnails for CBZ and EPUB Recently read rows after the cover decode change.
- The home Clear recent books action opened the confirm bar with the Settings copy. Cancel kept recents and covers. Confirm cleared entries and returned to the empty home state with the action hidden.
- The clean Reader view hid the bottom progress scrubber from paint and semantics while the toolbar was hidden. Tapping the page showed the toolbar and the bottom progress scrubber returned.
- Reader settings showed live typography and side padding controls, and the Reader toolbar showed the restored Table of contents, Bookmark, and Highlight actions.
- File manager Locations, Download folder view, and Settings screens were captured in docs/images/v14-*.png.
- Emulator and Gradle daemons stopped after testing.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. Upgrading from v1.4.3 works in place.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 42, D1 to D377, 0 OPEN, 1021 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 137 Flutter tests, 46 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 1021 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.4 EXPECTED_CODE=11 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.4, versionCode 11, 79021582 bytes, SHA-256 f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049.
- Oracle release authorization D376.

## Open loops

- Physical Tecno Spark 30C acceptance for v1.4.4 remains pending, including OEM All files access and real-device feel.
- The full 39-file real browsing corpus gate was not rerun on v1.4.4. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun on v1.4.4.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
