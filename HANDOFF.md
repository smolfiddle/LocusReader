# HANDOFF — v1.5.2 released under D397

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 49, D1–D398, 0 OPEN, 1128 single-claim ACs
Contract hash: `92a34d7d6faf253cf1a5b760ca2f01243abe91e9fd3439a5f28599dffc678116`
Release: `v1.5.2`, versionCode 15, APK SHA-256 `392313a0874e9a0942d71eadb79ffa5440919cfd47b9153a5d189692ef39b739`, size 79218044 bytes, package `dev.smolfiddle.locusreader`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.5.2/locus-reader-1.5.2.apk`, `locus-reader-1.5.2-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.2
Baseline pin: v1.5.0 commit `9640154` (FROZEN rev 45, 1076 ACs, APK SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`).

## State
- v1.5.1 UI fix round (D392–D396, FROZEN rev 48) repairs directory recent duplicates and progress persistence with a deterministic `FolderIdentity.sessionKey`, v5 library.db dedupe migration, direct `books` progress commit for `image_folder` rows, and stored format as reopen `formatHint`; matches Horizontal image backgrounds to the active reading theme page token; returns Picker upper-left and system back directly to Recently read while breadcrumbs traverse ancestors; resolves status-bar polarity, pinstripe height, Grid tile alignment, disabled contrast, stale-row title width, double bottom inset, zoom-reset occlusion, fixed 120dp toolbar under large text, theme-token consistency across Reader and Settings, and center-tap toolbar toggle above 1x zoom; replaces README screenshots with `docs/images/locus-features.gif`.
- Automated verification for the UI fix round: 14-gate sweep PASS, 160 Flutter tests, 49 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1122 ACs accounted, gate-check PASS on `spec/ui-fix-findings.md`.
- API 36 emulator receipts for the UI fix round (`Medium_Phone_API_36.1`, 1536 MB, 2 cores, swiftshader_indirect, no snapshot; locally signed in-place install over v1.5.1): v5 migration collapsed two baseline `Pictures` rows into one; advancing to page 3 saved 50% progress and two subsequent reopens restored page 3 with one row; Dark/Sepia/Light Horizontal pages matched their theme tokens with correct status-bar polarity; upper-left and system back from nested `Pictures` returned to Recently read; Grid tiles equal height; Sort sheet bottom bevel visible; zoom-reset button clear of bottom progress strip; stationary center tap at 2x zoom toggled the toolbar. 12 numbered screenshots with receipts in `/tmp/opencode/ui-evidence`. Emulator and Gradle daemons stopped; host memory verified.
- v1.5.1 patch release under D390 ships the D389 regression fixes: GET_PAGE Base64-bounds only images with real sub-1 bounded render scaling and PDF default 1.5x scale, text and HTML payloads return unchanged, PAYLOAD_TOO_LARGE maps to Reload, EpubRenderer document access is serialized, Grid tiles open across the full tile area, external directory back reloads Locations, prior sessions retire atomically while preserving the active transient VIEW grant, Clear recent books protects pinned subfolder and legacy tree grants, the continuous text status-bar gutter stays sticky, and plugin dispose is idempotent with EPUB view disposal.
- Automated verification: 14-gate sweep PASS, 154 Flutter tests, 48 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1097 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.5.1, versionCode 14, package `dev.smolfiddle.locusreader`, no INTERNET, notices parity.
- API 36 emulator receipts: signed v1.5.1 installed in place over v1.5.0, version metadata verified, Tearmoon EPUB opened from Recently read with no error or Re-pick prompt and rendering text, Ch 2 CBZ pages 1 and 2 rendered. Earlier same-code D389 checks verified Horizontal and Vertical EPUB, Note TXT top gutter, Bofuri EPUB, Ch 1 and Ch 2 CBZ, Arc Upheaval PDF, and Grid tile edge tap. Emulator and Gradle daemons stopped afterward; host memory verified.
- Docs synced at v1.5.1 release: spec rev 47, D1–D391, snapshot, acceptance flows, README, AGENTS, HANDOFF, ARCHITECTURE, V14-VERIFICATION, V15-REGRESSION-FIX, RELEASE-NOTES-V151, RELEASE-NOTES, RELEASE-CANDIDATE, THIRD_PARTY_NOTICES, ADR 0005.
- Docs synced at UI fix round: spec rev 48, D1–D396, snapshot, acceptance flows, ui-fix-findings, AGENTS, HANDOFF, README (`locus-features.gif`), ARCHITECTURE, FORMATS, PRIVACY, features/picker_recent README, ADR 0005, V151-UI-FIX.
- Release CI: main and tag v1.5.2 runs both completed success. Downloaded release APK checksum re-verified against `SHA256SUMS` OK.

## Open loops recorded under D390
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun for v1.5.1. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun for v1.5.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/locus-release.jks` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
