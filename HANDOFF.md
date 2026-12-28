# HANDOFF — v1.4.4 released under D376

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 42, D1–D377, 0 OPEN, 1021 single-claim ACs
Contract hash: `bb7d2cb3b5b5188cfa1bf2256a6c464c35a75c5ed3b03c6233f9123ba3ff7184`
Release: `v1.4.4`, versionCode 11, APK SHA-256 `f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049`, size 79021582 bytes, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.4/locus-reader-1.4.4.apk`, `locus-reader-1.4.4-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.4
Baseline pin: v1.4.3 commit `ec8861a` (FROZEN rev 41, 1002 ACs, APK SHA-256 `7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c`).

## State
- v1.4.4 patch release under D376 implements D372–D375: full-width Clear recent books action below Recently read on Picker home with the Settings confirm bar dialog, Reader bottom progress scrubber shown only while the toolbar is visible with text/list bottom padding at gesture inset plus 16dp, final transparent Platinum logo in `assets/logo.png` and `docs/images/locus-logo.png` with Android launcher icons replaced at mdpi through xxxhdpi, and reliable Recently read cover decode using an inline 384 px bounded target under the 2048 px ceiling with a 5000 ms Flutter envelope and up to two retry attempts.
- Automated verification: 14-gate sweep PASS, 137 Flutter tests, 46 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1021 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.4, versionCode 11, no INTERNET, notices parity.
- API 36 emulator receipts: Picker home showed CBZ and EPUB cover thumbnails, Clear recent books opened the confirm bar with the Settings copy, Cancel kept recents, Confirm cleared entries and returned to the empty home with the action absent, clean Reader hid the bottom progress scrubber from paint and semantics while the toolbar was hidden, tapping showed the toolbar and scrubber, and Locations, folder view, Settings, Reader toolbar, and Reader settings were captured in `docs/images/v14-*.png`. Emulator and Gradle daemons stopped afterward.
- Docs synced: README with logo and v1.4.4 screenshots, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V144, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, spec trio, and snapshot.

## Open loops recorded under D376
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.4. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.4.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
