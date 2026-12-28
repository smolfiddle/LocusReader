# ADR 0005: v1.4 Reading Modes and UI Cohesion (D323–D352)

## Status

Accepted, frozen in specification revision 37, released in v1.4.0 under D353 with revision 38, and patched in v1.4.1 under D354 with revision 39. (D352) (D353) (D354)

## Context

The v1.3.0 phone pass reported a permanent Page zoom overlay, mode-less reading gestures, slow Tap page turns on image formats, EPUB cover pages that would not drag-scroll, a blue-tinted dark chrome, asymmetric Settings controls, Material pill switches beside bevel controls, generic pinned folder labels, non-symmetrical confirm dialogs, empty-state bokeh, and about/privacy copy needing revision. (D323) (D328) (D336)

## Decision

- Two global persisted reading modes, Tap and Scroll/Swipe, default Scroll/Swipe, selectable for all formats from the Reader toolbar and Reader settings sheet. Tap mode fits the full page, turns by edge tap or horizontal swipe, disables vertical drag, and snaps EPUB screenfuls. Scroll/Swipe mode provides continuous vertical lists or EPUB scroll, horizontal swipe page/screenful turns, and edge-tap turns. (D323) (D324) (D341)
- Image-bearing Tap turns use a separate bounded three-entry in-memory decoded-page prefetch cache and a quiet 120–180 ms slide; cached pages swap without waiting on the bridge. (D325) (D340)
- EPUB WebView takes eager gestures, receives single-finger vertical drags, scrolls cover pages, updates reading mode view-scoped without reload, and supports Tap screenful snap. (D326) (D344)
- Dark Platinum uses `#121212` chrome, `#161514` page, retained blue header gradient `#0A246A`→`#153A63`, `#6E8291` separation, `#4E667A` track, `#E6EDF2`/`#ECEAE4` text, and the existing accent swatches. (D328) (D351)
- Reading content is full-bleed edge-to-edge with no permanent 24dp inset or toolbar top strip; the permanent zoom overlay is removed in favor of Settings zoom controls and a 48dp Reset zoom above 1x; empty-state bokeh is removed. (D327) (D329) (D330)
- Standalone icon controls share a 48dp square 1px bevel button. Format handlers use square bevel switches with visible ON/OFF; Reading theme uses three equal square bevel tiles; Session cache cap retains beveled radios; Settings keeps six areas in order with full-width stacked actions and two-segment red X / green check confirm bars plus full-width informational close bars. (D331) (D332) (D333) (D335) (D342) (D348)
- Any folder can be pinned as a metadata-only shortcut. `pinned_folders` in `library.db` v4 stores uri, label, kind, nullable tree_grant, created_at; real names resolve from `File.name` or SAF `DISPLAY_NAME`; one Pinned folders list appears in Locations and Settings; SAF root unpin revokes permission and cascades child pins; export omits pinned_folders. Bridge schemas are frozen in `docs/V14-INTERFACES.md`. (D334) (D343) (D344) (D345) (D346) (D347)
- About/privacy is revised into About, Privacy, and Diagnostics with app version from `appVersion`, license/notices, offline no-telemetry privacy facts, and the local log viewer. Image folders are re-verified with HEIC/HEIF support. (D336) (D337)

## Consequences

The no-copy invariant, `"r"`-only descriptors, `SeekableSource`-only parsers, metadata-only `library.db`, no `INTERNET` permission, four surfaces, six Settings areas, and D314 signing identity remain unchanged. The amendment adds 132+ single-claim ACs and a recorded pruning-budget waiver; the 14-gate sweep, Flutter/JVM tests, and spec verifiers stay green. (D338) (D349) (D352)
