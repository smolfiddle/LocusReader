# HANDOFF — v1.5.1 released under D390

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 47, D1–D391, 0 OPEN, 1097 single-claim ACs
Contract hash: `866e221ee381a5a69444e8bd8ed56784c5814f4be5409e10e3adaa206d1c46d8`
Release: `v1.5.1`, versionCode 14, APK SHA-256 `c92d33abc355cbe193a657017a341958e54ca61dc18061fb9595fbd43b6e6df0`, size 79201653 bytes, package `dev.smolfiddle.locusreader`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.5.1/locus-reader-1.5.1.apk`, `locus-reader-1.5.1-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.1
Baseline pin: v1.5.0 commit `9640154` (FROZEN rev 45, 1076 ACs, APK SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`).

## State
- v1.5.1 patch release under D390 ships the D389 regression fixes: GET_PAGE Base64-bounds only images with real sub-1 bounded render scaling and PDF default 1.5x scale, text and HTML payloads return unchanged, PAYLOAD_TOO_LARGE maps to Reload, EpubRenderer document access is serialized, Grid tiles open across the full tile area, external directory back reloads Locations, prior sessions retire atomically while preserving the active transient VIEW grant, Clear recent books protects pinned subfolder and legacy tree grants, the continuous text status-bar gutter stays sticky, and plugin dispose is idempotent with EPUB view disposal.
- Automated verification: 14-gate sweep PASS, 154 Flutter tests, 48 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1097 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.5.1, versionCode 14, package `dev.smolfiddle.locusreader`, no INTERNET, notices parity.
- API 36 emulator receipts: signed v1.5.1 installed in place over v1.5.0, version metadata verified, Tearmoon EPUB opened from Recently read with no error or Re-pick prompt and rendering text, Ch 2 CBZ pages 1 and 2 rendered. Earlier same-code D389 checks verified Horizontal and Vertical EPUB, Note TXT top gutter, Bofuri EPUB, Ch 1 and Ch 2 CBZ, Arc Upheaval PDF, and Grid tile edge tap. Emulator and Gradle daemons stopped afterward; host memory verified.
- Docs synced: spec rev 47, D1–D391, snapshot, acceptance flows, README, AGENTS, HANDOFF, ARCHITECTURE, V14-VERIFICATION, V15-REGRESSION-FIX, RELEASE-NOTES-V151, RELEASE-NOTES, RELEASE-CANDIDATE, THIRD_PARTY_NOTICES, ADR 0005.

## Open loops recorded under D390
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun for v1.5.1. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun for v1.5.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/locus-release.jks` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
