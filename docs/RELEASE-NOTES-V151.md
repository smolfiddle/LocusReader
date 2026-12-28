# Locus Reader v1.5.1 Release Notes

Locus Reader 1.5.1 is a patch release that repairs regressions introduced in 1.5.0. Horizontal and Vertical reading work again for EPUB, text, CBZ, and PDF. The false Re-pick file prompt is gone, large pages load through the bounded render loop, and taps work across full Grid tiles.

## Fixes in 1.5.1

- **EPUB and text pages load again.** GET_PAGE now Base64-bounds only image payloads. Text and HTML pages return unchanged, so EPUB chapters no longer fail with a base64 error or show the generic Re-pick file prompt.
- **Large comic and PDF pages render.** The bounded render loop now honors sub-1 scale ceilings and retries until a page fits the 512 KiB inline budget. PDF pages start at the default 1.5x scale again.
- **Clearer oversized page error.** A page that cannot fit the inline budget now shows a Reload action instead of asking you to re-pick the file.
- **Grid taps fixed.** Grid tiles open from anywhere on the tile, including padding and edges.
- **Directory browser back fixed.** Backing out of a folder opened from an external directory URI reloads Locations.
- **Session grants stay valid.** Opening a new VIEW book retires prior sessions atomically without revoking the new book's transient grant. Clear recent books preserves pinned subfolder tree grants and legacy folder grants.
- **EPUB stability.** Active EPUB document access is serialized across worker and WebView threads. Plugin disposal is idempotent and disposes registered EPUB views.
- **Vertical text gutter.** The status-bar gutter stays outside the scrolling text list while the 16dp item gutter supplies readable text clearance.

## Upgrade

- Version: 1.5.1, versionCode 14, package dev.smolfiddle.locusreader.
- Updates v1.5.0 in place with the same pinned D314 signing certificate.
- Requires Android 11 or newer.

## Verification

- Contract: FROZEN revision 47, D1 to D391, 0 OPEN, 1097 acceptance criteria.
- Baseline pin: v1.5.0 commit 9640154, revision 45, 1076 ACs, APK SHA-256 2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b.
- Local sweep: 14 gates PASS, 154 Flutter tests, 48 JVM unit tests, zero analyzer issues, zero secret findings.
- Spec gates: strict new AC verifier PASS, snapshot diff PASS, coverage PASS for 1097 ACs.
- Signing gate: versionName 1.5.1, versionCode 14, v1 JAR, v2, v3, pinned certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea, no INTERNET permission, third-party notices parity.
- Release APK: 79201653 bytes, SHA-256 c92d33abc355cbe193a657017a341958e54ca61dc18061fb9595fbd43b6e6df0.
- API 36 emulator: installed v1.5.1 in place over v1.5.0, verified versionName 1.5.1 and versionCode 14, opened Tearmoon EPUB from Recently read with no error prompt, verified reading text rendered, and opened Ch 2 CBZ with pages 1 and 2 rendered.
- Emulator and Gradle daemons stopped afterward, with host memory verified.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- The full 39-file real browsing corpus gate was not rerun for v1.5.1. Selected files from LN-MANGA_ETC were opened on the API 36 emulator during the regression fix and release smoke.
- The 8 mapped device flows were not rerun for v1.5.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
