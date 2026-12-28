# ADR 0005: v1.4 Reading Modes and UI Cohesion (D323–D363)

## Status

Accepted, frozen in specification revision 37, released in v1.4.0 under D353 with revision 38, patched in v1.4.1 under D354 with revision 39, and patched in v1.4.2 under D361 with revision 40. (D352) (D353) (D354) (D357) (D361)

## Context

The v1.3.0 phone pass reported a permanent Page zoom overlay, mode-less reading gestures, slow Horizontal page turns on image formats, EPUB cover pages that would not drag-scroll, a blue-tinted dark chrome, asymmetric Settings controls, Material pill switches beside bevel controls, generic pinned folder labels, non-symmetrical confirm dialogs, empty-state bokeh, and about/privacy copy needing revision. (D323) (D328) (D336)

## Decision

- Two global persisted reading modes, Horizontal (formerly Tap) and Vertical (formerly Scroll/Swipe), default Vertical, selectable for all formats from the Reader toolbar and Reader settings sheet, with legacy stored values mapped to the renamed modes. Horizontal mode fits the full page, turns instantly by edge tap or horizontal swipe, disables vertical drag, and advances EPUB screenfuls instantly. Vertical mode provides continuous vertical lists or EPUB scroll, natural vertical drag, instant horizontal swipe page or screenful turns, and disables left/right edge taps while center tap still toggles the toolbar. Movement beyond touch slop suppresses taps. (D323) (D324) (D341) (D355) (D356)
- Image-bearing Horizontal turns use a separate bounded three-entry in-memory decoded-page prefetch cache and swap cached pages instantly without waiting on the bridge; all horizontal slide, drag-follow, snap, and smooth screenful animations are removed. (D325) (D340) (D356)
- EPUB WebView takes eager gestures, receives single-finger vertical drags, scrolls cover pages, updates reading mode view-scoped without reload, advances screenfuls instantly on edge tap or horizontal swipe, disables edge taps in Vertical mode, and reports trailing scroll progress for exact restore. (D326) (D344) (D355) (D356) (D359)
- Dark uses `#121212` chrome, `#161514` page, retained blue header gradient `#0A246A`→`#153A63`, `#6E8291` separation, `#4E667A` track, `#E6EDF2`/`#ECEAE4` text, and the existing accent swatches; the theme name is simply Dark everywhere. (D328) (D351) (D360)
- Reading content is full-bleed edge-to-edge with no permanent 24dp inset or toolbar top strip; the permanent zoom overlay is removed in favor of Settings zoom controls and a 48dp Reset zoom above 1x; empty-state bokeh is removed. (D327) (D329) (D330)
- Standalone icon controls share a 48dp square 1px bevel button. Format handlers use square bevel switches with visible ON/OFF; Reading theme uses three equal square bevel tiles; Session cache cap retains beveled radios; Settings keeps six areas in order with full-width stacked actions and two-segment red X / green check confirm bars plus full-width informational close bars. (D331) (D332) (D333) (D335) (D342) (D348)
- Any folder can be pinned as a metadata-only shortcut. `pinned_folders` in `library.db` v4 stores uri, label, kind, nullable tree_grant, created_at; real names resolve from `File.name` or SAF `DISPLAY_NAME`; one Pinned folders list appears in Locations and Settings; SAF root unpin revokes permission and cascades child pins; export omits pinned_folders. Bridge schemas are frozen in `docs/V14-INTERFACES.md`. (D334) (D343) (D344) (D345) (D346) (D347)
- About/privacy is revised into About, Privacy, and Diagnostics with app version from `appVersion`, license/notices, offline no-telemetry privacy facts, and the local log viewer. Image folders are re-verified with HEIC/HEIF support. (D336) (D337)
- The Reader toolbar keeps its 120dp two-row height with a full-width interactive progress scrubber in row two; Table of contents, Bookmark, and Highlight and note move into the Reader settings sheet. Reader close awaits platform close before Picker rebuilds, persistable single-document VIEW grants persist while non-persisted grants revoke on close, recents rows expose `accessible` and show visible Re-pick on inaccessible rows, the Flutter cover envelope is 1500 ms around a 250 ms Android decode with one retry and archive cache cleanup, and reading position flushes on close, back, pause, inactive, and detach with fine CFI, page, and continuous `@fraction` restoration. (D357) (D358) (D359) (D363)

## Consequences

The no-copy invariant, `"r"`-only descriptors, `SeekableSource`-only parsers, metadata-only `library.db`, no `INTERNET` permission, four surfaces, six Settings areas, and D314 signing identity remain unchanged. The amendment adds 132+ single-claim ACs and a recorded pruning-budget waiver; the 14-gate sweep, Flutter/JVM tests, and spec verifiers stay green. (D338) (D349) (D352)
