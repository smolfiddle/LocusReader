# HANDOFF — v1.4.1 released under D354

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 39, D1–D354, 0 OPEN, 928 single-claim ACs
Contract hash: `a4df36edb13eb8528bd5ffbf43887d537c43aec22d12da42735c879b9f2ef29c`
Release: `v1.4.1`, versionCode 8, APK SHA-256 `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.1/locus-reader-1.4.1.apk`, `locus-reader-1.4.1-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.1
Baseline pin: v1.3.0 commit `13d4d5b` (FROZEN rev 36, 698 ACs).

## State
- v1.4.1 patch release under D354 fixes three emulator-test defects in v1.4.0: Tap-mode EPUB vertical drag is inert, Reading theme tiles keep equal height, and image folder Recent rows open directly without Re-pick and show the full title.
- API 36 emulator receipts cover Dark Platinum chrome, Tearmoon cover drag scroll, Scroll/Swipe and Tap modes, center tap, Reader settings, image folder open and page turn, first-image recent cover, pinned folder real-name pin and unpin, Format handler ON and OFF switches, Reading theme switching, About and privacy version and copy, export redaction and pinned table omission, diagnostic log close, confirm bar cancel and confirm, cleared recents empty state with no bokeh, recents image-folder direct reopen, and inert Tap-mode EPUB vertical drag after fix.
- Automated verification: 14-gate sweep PASS, 111 Flutter tests, 42 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 928 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.1, versionCode 8, no INTERNET, notices parity.
- Docs synced: README, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V141, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, review-findings-v14.

## Open loops recorded under D354
- Physical Tecno Spark 30C acceptance remains pending. The Oracle will install the release on the phone with gh.
- Full 39-file real browsing corpus gate not rerun on v1.4.1. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.1.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
