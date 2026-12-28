# HANDOFF — v1.4 verified working tree (unreleased)

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 37, D1–D352, 0 OPEN, 924 single-claim ACs
Contract hash: `4811a3b6962dc53a520fcfc2141785ca956a4ad46ed78a4c2a6de305b8e6c27c`
Baseline pin: v1.3.0 commit `13d4d5b` (FROZEN rev 36, 698 ACs).
Public release: v1.3.0 remains https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0. v1.4 is not released, tagged, or pushed.

## State
- v1.4 implemented: Tap and Scroll/Swipe reading modes with global persistence and Scroll/Swipe first-launch default; three-entry in-memory Tap prefetch cache; continuous vertical paged and text lists; full-bleed reader layout; EPUB WebView eager gestures, cover drag scroll, screenful snap in Tap mode, and view-scoped reading mode.
- Dark Platinum tokens (#121212 chrome, #161514 page, #4E667A track, #E6EDF2/#ECEAE4 text, blue header retained); theme label Dark Platinum.
- Permanent Page zoom overlay removed; zoom stays in Reader settings and a 48dp square Reset zoom appears only above 1x. Home bokeh removed.
- Unified 48dp square bevel icon buttons; square bevel Format handler switches with visible ON/OFF; three square Reading theme tiles; beveled radios remain for Session cache cap; Settings keeps six areas in order with full-width stacked actions.
- Confirm/cancel dialogs use the two-segment red X / green check bar; informational dialogs use the full-width close bar.
- Pinned folders: any folder pin/unpin, real names resolved from File.name or SAF DISPLAY_NAME, one Pinned folders list in Locations and Settings, metadata-only `pinned_folders` table in library.db v4, SAF root unpin revokes grant and cascades child shortcuts, export omits pinned_folders; bridge methods in `docs/V14-INTERFACES.md`.
- About / privacy revised into About, Privacy, Diagnostics with versionName/versionCode via `appVersion`.
- Image folders re-verified with HEIC/HEIF recognized.
- Spec trio, freeze snapshot, review ledger, ADR 0005, interfaces, feature docs, architecture, privacy, formats, and V14 verification synced.

## Open loops
- v1.4 has not been pushed, tagged, or released. Await explicit Oracle release instruction.
- Full 39-file corpus gate and 8 mapped device flows not rerun on v1.4.
- Physical Tecno Spark 30C acceptance pending, especially real-device EPUB drag scrolling, reading modes, pinned folder OEM picker behavior, and UI feel.
- Two constrained emulator smoke attempts were aborted (host OOM; low-memory single-core AVD system ANR); no emulator receipts claimed for v1.4. Emulator and Gradle daemons are stopped.
- Signed release candidate built locally at `../release/v1.4.0/locus-reader-1.4.0.apk`, SHA-256 `df500d2bcdc80f5abdea2bbb4d563f1480ab4da6b1d91110a5ff4886fcc6f4c3`, versionName 1.4.0, versionCode 7, signing gate PASS. Not pushed, tagged, or released.
- Live Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
