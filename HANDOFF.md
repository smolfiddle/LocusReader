# HANDOFF — v1.5.0 released; local regression fix under D389

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 46, D1–D389, 0 OPEN, 1090 single-claim ACs
Contract hash: `3fe3de148f5a11dc93233237a0f6a61b8bb39e53c0369a3de00067731f1f9808`
Public release: `v1.5.0`, versionCode 13, APK SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`, size 79201650 bytes, package `dev.smolfiddle.locusreader`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Local D389 regression candidate: `build/app/outputs/flutter-apk/app-release.apk`, 79.2 MB, SHA-256 `dccbc5831ea33c341b0cf8ae6aa1a04fafef192402555a42c43b471b1381c933`, versionName 1.5.0, versionCode 13, signed with the pinned D314 certificate. Not pushed, tagged, or released.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.0
Baseline pin: v1.4.5 commit `4ad1bdd` (FROZEN rev 44, 1032 ACs, APK SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`).

## State
- D389 fixes the v1.5.0 regressions found from the user report and regression audit: GET_PAGE now Base64-bounds only images through a real sub-1 bounded render loop, preserves the PDF 1.5x default scale, and returns text and HTML unchanged; PAYLOAD_TOO_LARGE maps to Reload instead of Re-pick; EpubRenderer serializes shared active document access; Grid tiles open across their full tile area; external directory browser back reloads Locations; prior sessions retire atomically without revoking another session's transient VIEW grant; Clear recent books preserves pinned subfolder and legacy tree grants; the continuous text status-bar gutter stays sticky; plugin dispose is idempotent and disposes EPUB views.
- Verified on `/home/jjjarder/Desktop/LN-MANGA_ETC` staged to `/sdcard/LN-MANGA_ETC` on API 36: Tearmoon EPUB recents open, Horizontal edge tap, center tap toolbar, Vertical scroll; Bofuri EPUB cover and illustration scroll; Note TXT top gutter; Ch 1 and Ch 2 CBZ multi-page rendering; Arc Upheaval PDF pages 1 and 2; Grid tile edge tap opening Arc Upheaval.
- Automated verification: 14-gate sweep PASS, 154 Flutter tests, 48 JVM tests, zero analyzer issues, zero secret findings, 1090 ACs accounted, spec verifiers PASS, signing gate PASS for v1/v2/v3 pinned certificate, version metadata, no INTERNET, notices parity. Full details in `docs/V15-REGRESSION-FIX.md`.
- Docs synced: spec rev 46, D1–D389, snapshot, acceptance flows, AGENTS, HANDOFF, ARCHITECTURE, reader feature README, ADR 0005, V15-REGRESSION-FIX.

## Open loops
- Public release of the D389 fix awaits user instruction to bump/push/tag/release.
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate was not rerun for the fix. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows were not rerun for the fix.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
