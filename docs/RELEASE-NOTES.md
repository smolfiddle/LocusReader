# Locus Reader v1.4.1 Release Notes

Locus Reader 1.4.1 is a patch release fixing three defects found during emulator testing of v1.4.0. It keeps the v1.4 reading modes, Dark Platinum, full-bleed reader, unified square bevel controls, pinned folders, About and privacy revision, and image-folder support.

## Fixes in 1.4.1

- Tap mode EPUB vertical drag is now inert. The WebView reading-mode update writes touch-action with important priority and a single-finger touchmove guard blocks vertical panning while Tap mode is active. Scroll/Swipe mode keeps continuous vertical dragging.
- Reading theme tiles now reserve equal two-line label and check slots so Dark Platinum, Light, and Sepia stay equal in height on narrow screens and at large dynamic type.
- Image folder rows in Recently read now open directly and show the full folder title. They no longer display a Re-pick file button that blocked row opening.

## Emulator findings that drove this patch

The API 36 emulator pass on the signed v1.4.0 APK verified the main flows and found the three defects above. After the fixes:

- Tap mode EPUB vertical drag kept progress at chapter 4 0 percent while an edge tap advanced to chapter 5.
- Image folder recent rows reopened Page 1 directly after the row tap.
- Reading theme tiles kept equal height in the 360dp widget and emulator layout checks.

## Verified behavior retained

- Dark Platinum true dark chrome with the blue pinstripe header and square bevel Settings and Back controls.
- EPUB cover drag-scroll, chapter advance, Scroll/Swipe horizontal screenful turns, Tap screenful snap, center tap toolbar toggle, and auto-hide.
- Reader settings mode controls, image folder zoom controls in the sheet, and no permanent Page zoom overlay.
- Image folder open, full-screen image display, page turn, first-image recent cover thumbnail, and direct recent row reopen.
- Pinned folders with real folder names, pin and unpin, Settings list, and one Pinned folders list in Locations.
- Format handlers square bevel switches with visible ON and OFF, Reading theme tiles, Session cache cap radios, full-width Settings actions, About, Privacy, Diagnostics, and Version 1.4.1 build 8.
- Confirm bar with equal red X cancel and green check confirm segments, informational close bar, metadata export path redaction and pinned_folders omission, local diagnostic log sheet, cleared recents, and empty state with no bokeh.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. Upgrading from v1.4.0 works in place.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 39, D1 to D354, 0 OPEN, 928 single-claim acceptance criteria.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 111 Flutter tests, 42 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 928 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.1 EXPECTED_CODE=8 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.1, versionCode 8, SHA-256 e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7.
- Oracle release authorization D354.

## Open loops

- Physical Tecno Spark 30C acceptance for v1.4.1 remains pending, including OEM All files access and real-device feel.
- The full 39-file real browsing corpus gate was not rerun on v1.4.1. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun on v1.4.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
