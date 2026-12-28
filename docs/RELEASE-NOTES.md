# Locus Reader v1.4.0 Release Notes

Locus Reader 1.4.0 adds two coherent reading modes, instant prefetched image page turns, EPUB cover drag-scroll repairs, Dark Platinum, full-bleed reading content, unified square bevel controls, symmetrical dialogs, real-name pinned folders, and a revised About and privacy area.

## Reading modes and speed

- Two global reading modes, Tap and Scroll/Swipe, selectable for every format from the Reader toolbar and Reader settings sheet, persisted across launches, and defaulting to Scroll/Swipe on first launch.
- Tap mode fits a full page, turns pages on edge tap or horizontal swipe, ignores vertical drag, and advances EPUB by one screenful with a snap.
- Scroll/Swipe mode adds a continuous vertical list for paged and text formats, free vertical scrolling, horizontal swipe page or screenful turns, edge-tap page turns, and continuous vertical EPUB chapters.
- Image-bearing Tap turns prefetch previous, current, and next decoded pages in a bounded three-entry in-memory cache, swap cached adjacent pages without waiting on the bridge, follow horizontal drag with a quiet 120 to 180 ms slide, and swap instantly when system animations are disabled. Prefetch never writes book bytes to disk.
- EPUB WebView now receives single-finger vertical drags through an eager gesture recognizer, cover pages no longer trap the reader, the view updates reading mode without reloading, and horizontal swipes advance one screenful in both modes.

## Dark Platinum and full-bleed layout

- Dark mode is Dark Platinum: neutral charcoal chrome #121212, warm charcoal page #161514, keeping the blue pinstripe header gradient #0A246A to #153A63, #6E8291 separation, #4E667A progress track, #E6EDF2 chrome text, and #ECEAE4 page text. All contrast pairs remain WCAG AA.
- Reader content fills the display edge to edge with no permanent 24dp horizontal inset and no reserved toolbar strip. Images fit the full viewport without cropping, text uses edge padding up to 16dp, and the floating toolbar overlays content.
- The permanent Page zoom overlay is removed. Zoom controls live in Reader settings, and a compact 48dp square Reset zoom appears only while zoom exceeds 1x, independent of toolbar visibility.
- Empty-state bokeh is removed from Picker and Recents.

## Unified Platinum controls and settings

- Standalone icon controls use one shared 48dp square 1px-bevel button across app bars, rows, notices, and sheet headers. Back, Settings gear, folder next arrows, pin and unpin controls, first-run dismiss, and log close all match.
- Format handlers use a square bevel switch with a raised square thumb and visible ON or OFF state. Reading theme uses three equal square bevel tiles for Dark Platinum, Light, and Sepia that wrap on narrow screens. Session cache cap keeps beveled radio marks.
- Settings keeps its six areas in the existing order with unified section panels, full-width stacked action buttons, and equal inset symmetry.
- Confirm and cancel dialogs use a full-width 48dp two-segment bar with a red X cancel on the left and a green check confirm on the right. Informational dialogs use a full-width close bar.

## Pinned folders

- Any folder can be pinned or unpinned from the file manager with visible pinned state and real folder names resolved from File.name or SAF DISPLAY_NAME.
- Locations and Settings each show one Pinned folders list sourced from the metadata-only pinned_folders table added in library.db version 4. pinned_grants remains the internal SAF permission store.
- Unpinning a SAF root revokes its persistable read permission, removes its grant row, and cascade-removes child shortcut pins. Unpinning a direct folder or SAF child removes only the shortcut.
- Revoked grants prune before rendering, ungranted rows are omitted, and stale opens report GRANT_MISSING.
- Exported metadata JSON omits pinned_folders entirely.
- New frozen bridge schemas for readingMode, setReadingMode, pinnedFolders, pinFolder, unpinFolder, appVersion, EPUB view setReadingMode, and the pinned_folders table live in docs/V14-INTERFACES.md.

## About, privacy, and image folders

- About and privacy is revised into About, Privacy, and Diagnostics. About shows the app name, versionName, versionCode, Apache-2.0 license, and UnRAR and third-party notices. Privacy states offline operation, no INTERNET permission, no telemetry, no book copies, optional All files access with SAF fallback, metadata-only library.db, in-memory covers, and read-only in-place opens. Diagnostics holds the local-only log viewer with no transmission.
- Image folders keep Open as image folder and in-memory first-image covers, and HEIC and HEIF extensions are recognized by directory classification and rendering.

## Invariants preserved

- Absolute no-copy invariant, "r"-only descriptors, SeekableSource-only parsers, metadata-only library.db, and no INTERNET permission.
- v1, v2, and v3 APK signing with the pinned D314 certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea. Upgrading from v1.3.0 works in place.
- Four surfaces, six Settings areas, quiet Platinum chrome, and AA contrast rules.

## Acceptance

- Contract: spec/spec.md FROZEN revision 38, D1 to D353, 0 OPEN, 926 single-claim acceptance criteria.
- Cold spec review closed with no blockers or majors in spec/review-findings-v14.md.
- Local sweep: bash tool/sweep.sh PASS 14 gates, including 109 Flutter tests, 42 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: verify-spec-outputs.sh spec --strict-new-ac PASS, spec-diff.py spec --snapshot spec/freeze-snapshot.json PASS, ac-runner.py coverage spec PASS 926 ACs accounted.
- Signing gate: EXPECTED_VERSION=1.4.0 EXPECTED_CODE=7 bash tool/verify-release-signing.sh PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no INTERNET permission, and third-party notices parity.
- Release APK: versionName 1.4.0, versionCode 7, SHA-256 df500d2bcdc80f5abdea2bbb4d563f1480ab4da6b1d91110a5ff4886fcc6f4c3.
- Oracle release authorization D353.

## Open loops

- Emulator and physical Tecno Spark 30C acceptance for v1.4.0 are not complete. A low-memory emulator attempt stopped at an Android system not-responding dialog, so real-device checks remain the next human gate, including EPUB cover drag scrolling, reading-mode feel, OEM All files access, and pinned folder naming.
- The full 39-file real browsing corpus gate was not rerun to green on v1.4.0. Historical v1.2.0 evidence retains its partial 30 of 39 receipts.
- The 8 mapped device flows were not rerun on v1.4.0.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Android WebView behavior was verified on prior emulator builds but not on the Tecno Spark 30C OEM WebView.
