# Locus Reader v1.5.0 Regression Fix (D389)

Date: 2026-12-28. Contract: FROZEN revision 46, D1–D389, 0 OPEN, 1090 ACs (`spec/spec.md` SHA-256 `3fe3de148f5a11dc93233237a0f6a61b8bb39e53c0369a3de00067731f1f9808`). This is a local post-v1.5.0 fix round under D389. The public v1.5.0 release remains unchanged and this build has not been pushed, tagged, or released.

## Defects found

- `GET_PAGE` routed every page through `boundedPage`, which ran `Base64.decode` on text and HTML payloads. EPUB chapters containing `=` failed with `bad base-64` at `<html xmlns=`, and plain text pages failed whenever padding state was invalid. The default error mapping became "Could not read this file. Re-pick file or try another document." with a Re-pick file button.
- `ceilingForScale` clamped image scales to at least 1.0, so the bounded render loop retried the same 2048 px encode up to four times. CBZ pages whose JPEG exceeded 512 KiB raw then failed with `PAYLOAD_TOO_LARGE`, leaving continuous lists with spinners and page turns without pages.
- PDF pages lost the renderer's 1.5x default scale because GET_PAGE passed 1.0.
- Grid tiles only opened from the narrow icon and label column; padding and tile edges ignored taps.
- Backing out of an external directory browser view did not reload Locations.
- Opening a new session retired prior sessions by calling `closeSession`, which revoked every transient grant, including the new VIEW book's grant. Concurrent opens could interleave session cleanup.
- Clear recent books could release a pinned subfolder's tree grant when the root was not stored in `pinned_grants`.
- Shared active EPUB document access was unsynchronized across worker and WebView threads.
- Plugin dispose was not idempotent and cleared EPUB views without disposing them.

## Fixes

- `boundedPage` now returns non-image pages unchanged, Base64-bounds only image pages, starts PDF at its 1.5x default scale, honors sub-1 scale ceilings in `ceilingForScale`, and retries down to 0.05 scale before failing. `PAYLOAD_TOO_LARGE` maps to a Reload action with a dedicated message.
- `EpubRenderer` serializes open, close, render, asset, and CFI access with one document lock.
- Grid tiles open from their full tile area including padding. Backing out of an external directory view reloads Locations.
- Prior sessions are retired atomically in `finishOpen`. Transient VIEW grants belong to their session, so closing another session never revokes the active book's grant. Pinned folder tree grants and legacy folder grants survive Clear recent books.
- Continuous text lists keep the status-bar gutter outside the scroll view with the 16dp item gutter providing text clearance.
- Plugin dispose is guarded by an atomic flag and disposes registered EPUB views.

## Verification

- 14-gate sweep: PASS, 154 Flutter tests, 48 JVM unit tests, zero analyzer issues, zero secret findings, spec verifiers PASS.
- Spec gates: `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS 1090 ACs accounted.
- Signed release candidate: `build/app/outputs/flutter-apk/app-release.apk`, versionName 1.5.0, versionCode 13, 79.2 MB, SHA-256 `dccbc5831ea33c341b0cf8ae6aa1a04fafef192402555a42c43b471b1381c933`, signing gate PASS for v1/v2/v3, pinned D314 certificate, version metadata, no INTERNET permission, and notices parity.
- API 36 emulator receipts on `/sdcard/LN-MANGA_ETC` staged from `/home/jjjarder/Desktop/LN-MANGA_ETC`:
  - Opened Tearmoon EPUB from Recently read with no error card. Chapter 1 rendered in Horizontal mode, edge tap advanced one screenful, center tap showed the toolbar, and Vertical mode scrolled continuously.
  - Opened Bofuri EPUB and scrolled through cover and color illustration pages in Vertical mode.
  - Opened Note TXT and confirmed the text starts below the status bar with the sticky gutter.
  - Opened Ch 1 and Ch 2 CBZ files and confirmed pages 1 and 2 rendered with no spinner-only gaps or PAYLOAD_TOO_LARGE error.
  - Opened Arc Upheaval PDF and confirmed pages 1 and 2 rendered in the continuous list.
  - Switched the file manager to Grid and tapped an Arc Upheaval tile edge outside the label column; the PDF opened.
  - Emulator and Gradle daemons stopped afterward, with host memory verified.
- Open loops remain: physical Tecno Spark 30C acceptance, full 39-file corpus rerun, 8 mapped device flows, live Tier 3 streaming-provider tests, and human acceptance signature. The D389 fix is local only and has not been pushed, tagged, or released.
