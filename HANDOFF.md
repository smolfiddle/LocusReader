# HANDOFF — v1.3.0 released under D322

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 36, D1–D322, 0 OPEN, 698 single-claim ACs
Contract hash: `516ca2d6c37ae1ff58298b05731fc158e288cb3c5099b2318e42ff5eac0d85b5`
Release: `v1.3.0`, versionCode 6, APK SHA-256 `16aa9f3f768fdaa289edd45afa6c45f306d25fb2bc0a6ba8e0b043c8a9f2bbf2`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.3.0/locus-reader-1.3.0.apk`, `locus-reader-1.3.0-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0
Baseline pin: v1.2.0 commit `b3d09e1` (FROZEN rev 34, 576 ACs).

## State
- v1.3.0 released: coherent single-entry file manager with All Files Access + SAF fallback, direct read-only Tier 1 opens, Settings All files access status, fixed SAF subfolder enumeration, and EPUB scroll reliability fixes (main-thread events, trailing-slash base href, null-safe style JS, no initial zero-fraction report overwriting restored fine CFI).
- Cold spec review closed with NO BLOCKERS OR MAJORS after a cold pass and two verification loops (`spec/review-findings-v13.md`). New decisions D316–D322.
- Android manifest declares `MANAGE_EXTERNAL_STORAGE` and keeps no `INTERNET`. Direct rows store `authority=local`, null `provider_root`, internal `file:` last_uri; exported metadata JSON redacts direct absolute paths.
- Local verification: `bash tool/sweep.sh` PASS 14 gates (94 Flutter tests, 40 JVM unit tests, 0 analyzer issues, 0 secret findings); spec verifiers PASS; `ac-runner.py coverage spec` PASS 698/698; signing gate PASS v1+v2+v3 pinned cert version 1.3.0/6; API 36 emulator receipts in `docs/V13-VERIFICATION.md` and `docs/verification/v13/`.
- Docs synced: README, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V13-INTERFACES, V11-INTERFACES note, ADR 0004, V13-VERIFICATION, RELEASE-NOTES-V13, RELEASE-NOTES, RELEASE-CANDIDATE, manifest, AGENTS, HANDOFF.
- GitHub release published with APK, evidence zip, and SHA256SUMS. CI passed on main and tag. Downloaded assets verified checksum.

## Open loops
- Full 39-file real browsing corpus gate not rerun to green on v1.3.0 (v1.2.0 evidence has 30/39 partial receipts; corpus driver adapted but not run).
- 8 mapped ac-runner device flows not rerun on v1.3.0; three selector lists updated.
- Physical Tecno Spark 30C acceptance of v1.3.0, including OEM All files access grant flow, pending.
- Live Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
