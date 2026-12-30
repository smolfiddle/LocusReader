# Locus Reader v1.5.1 UI Fix Round (D392–D396), shipped in v1.5.2 under D397

Date: 2026-12-30. Contract: FROZEN revision 50, D1–D399, 0 OPEN, 1130 ACs (`spec/spec.md` SHA-256 `be03e012bfac6462c6439843e63ce71fcc754c696716a39be8ff7fa627224121`).

## Owner-reported defects

- Reopening the `pictures` image folder from Recently read inserted a duplicate row every time and never saved progress.
- Horizontal image reading showed a white background even in Dark theme.
- The upper-left back control in the file/folder picker stepped to the parent directory instead of returning to the home screen.

## Root causes

- Directory rows had `fileOpened == null`, so `finishOpen` passed `knownHash = null` and `recordOpen` inserted a new `books` row with a fresh random `session_uuid` on every open. With `books.id = NULL`, `updateProgress` buffered progress in `pendingProgress` forever because the only flush ran inside `backfillHashLocked`, which directories never trigger. Reopening a row also omitted `formatHint`.
- `reader_screen.dart` forced `Colors.white` for Horizontal image formats under D369 and hardcoded dark loading ink.
- `_browserBack()` popped `_trail.last` until the trail emptied before closing the browser; header labels and error-recovery copy announced parent/Locations navigation.

## Fixes

- `FolderIdentity.sessionKey` derives a deterministic UUID from the folder URI and covering tree grant; both direct and SAF directory opens use it as `sessionUuid`, so `recordOpen` upserts one stable row. `LibraryDb.updateProgress` commits progress and locator directly for `image_folder` rows with NULL `id`. `_openRecent` passes `formatHint: book.format`. A v5 `library.db` migration collapses pre-existing duplicate folder rows, re-points bookmarks and annotations, and aligns the survivor with the deterministic key. (D392)
- `_readingBackground` returns `tokens.page` and loading ink uses `tokens.onPage`, so Horizontal image pages follow Dark charcoal #161514, Sepia parchment #F3E7D1, and Light #F5F7FA. (D393)
- `_browserBack()` always closes the browser to Picker home (Recently read); header and recovery labels say `Back to Recently read`; breadcrumbs remain the ancestor-folder navigation. (D394)
- UI spotlessness: theme-aware Android status and navigation bar overlay style, full-height pinstripe texture, equal-height Grid tiles, AA-safe disabled contrast and icon treatment, full-width stale-recent titles, single bottom gesture inset, visible zoom-reset button above the bottom progress strip, fixed 120dp Reader toolbar under large text, themed settings progress and numeric entry dialog, header-scoped search glyphs, consistent sheet prose and labels, aligned accent check slots, aligned format-handler rows, visible sort-sheet bottom bevel, and card action spacing. (D395)
- Above 1x zoom, only pointer movement beyond touch slop marks a pan so a stationary center tap still toggles the Reader toolbar. (D396)
- `README.md` Screenshots section now shows `docs/images/locus-features.gif`.

## Verification

- 14-gate sweep: PASS (160 Flutter tests, 49 JVM unit tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1130 ACs accounted).
- API 36 emulator receipts (`Medium_Phone_API_36.1`, 1536 MB, 2 cores, `swiftshader_indirect`, no snapshot; locally signed in-place install over v1.5.1):
  - v5 `library.db` migration collapsed the two baseline `Pictures` duplicate rows into one on upgrade.
  - Opening `Pictures` from Recently read, advancing to page 3, and closing saved 50% progress; two subsequent reopens showed one `Pictures` row at 50% and restored page 3.
  - Dark Horizontal `Pictures` used charcoal `#161514` letterboxing with light status/navigation icons; Sepia used parchment `#F3E7D1` with dark status/navigation icons; Light used `#F5F7FA`.
  - Picker upper-left back and Android system back from nested `Pictures` both returned to Recently read; breadcrumbs remained visible.
  - Grid tiles aligned to equal height; Sort sheet bottom bevel stayed visible above the gesture inset; full-height pinstripe headers covered the status inset.
  - Dark theme EPUB, CBZ, and Reader zoom controls rendered without theme-token leaks; zoom-reset button stayed fully visible above the bottom progress strip.
  - At 2x CBZ zoom, a stationary center tap toggled the toolbar after double-tap arbitration (D396); deterministic widget test added and passing.
  - Locally signed in-place upgrade candidate verified (same pinned D314 certificate as v1.5.1; not a public release).
  - Emulator and Gradle daemons stopped afterward; host memory verified.
