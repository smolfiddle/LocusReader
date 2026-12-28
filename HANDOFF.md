# HANDOFF — v1.4.2 released under D361

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 40, D1–D363, 0 OPEN, 964 single-claim ACs
Contract hash: `414d00e564aab07131d1186cb9f72f1dbccb205cd5ec9efe29f9305a805f647b`
Release: `v1.4.2`, versionCode 9, APK SHA-256 `0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48`, size 78744943 bytes, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.2/locus-reader-1.4.2.apk`, `locus-reader-1.4.2-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.2
Baseline pin: v1.4.1 commit `faa71e2` (FROZEN rev 39, 928 ACs, APK SHA-256 `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7`).

## State
- v1.4.2 patch release under D361 implements D355–D363: Horizontal and Vertical reading modes with legacy value migration, Vertical edge-tap disable with center tap and horizontal swipe retained, all horizontal slide animations removed, natural vertical scroll and tap-slop guard, full-width Reader progress scrubber with secondary actions moved to Reader settings, reliable Recents and CBZ covers with persisted single-document grants, visible Re-pick for inaccessible rows, 1500 ms Flutter cover envelope with retry and archive cleanup, exact reading position flush and restore including EPUB fine CFI and continuous `@fraction` locators, and Dark naming everywhere.
- Automated verification: 14-gate sweep PASS, 125 Flutter tests, 44 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 964 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.2, versionCode 9, no INTERNET, notices parity.
- API 36 emulator receipts: legacy tap preference mapped to Horizontal; Vertical edge tap inert; CBZ and EPUB swipe up advanced and swipe down moved back; Horizontal vertical drag inert and edge tap advanced instantly; full-width scrubber dragged to Page 6; ColorComic.cbz cover in Recents, 4 percent restore after close, and reopen after force-stop and relaunch; Tearmoon restored chapter 5 at 7 percent after back and 25 percent after Home plus force-stop relaunch; Reader settings showed Horizontal/Vertical controls plus Table of contents, Add bookmark, and Highlight and note.
- Docs synced: README, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V142, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, review-findings-v14, spec trio and snapshot.

## Open loops recorded under D361
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.2. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.2.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
