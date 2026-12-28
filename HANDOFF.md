# HANDOFF — v1.4.3 released under D370

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 41, D1–D371, 0 OPEN, 1002 single-claim ACs
Contract hash: `11dfe461c10d879ad499623ca73a561e935c39ac9369a2d467d49946171e0c3d`
Release: `v1.4.3`, versionCode 10, APK SHA-256 `7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c`, size 78810477 bytes, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.3/locus-reader-1.4.3.apk`, `locus-reader-1.4.3-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.3
Baseline pin: v1.4.2 commit `354fe58` (FROZEN rev 40, 964 ACs, APK SHA-256 `0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48`).

## State
- v1.4.3 patch release under D370 implements D364–D371: Pinned folders home button bar with no Locations duplicate, Picker kept offstage to return to exact folder on reader close, live persisted serif text size / line spacing / text side padding with steppers and numeric entry, unified ReaderModeSelector sheet from toolbar, persistent bottom progress strip with restored toolbar actions and removed transient loading bar, single-in-flight priority vertical image loader, and white Horizontal image page background.
- Automated verification: 14-gate sweep PASS, 133 Flutter tests, 45 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1002 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.3, versionCode 10, no INTERNET, notices parity.
- API 36 emulator receipts: Phase 1 verified pinned home empty state, LongComic 30-page CBZ fast scroll settling at Page 14 and 15 at 47 percent without stuck spinner, white Horizontal background with restored toolbar buttons and bottom progress, Reading mode sheet selector, Tearmoon Reader settings live steppers 16 to 18, 1.55 to 1.65, 24dp to 28dp, numeric entry dialog, and bottom progress visible with toolbar hidden. Phase 2 verified Back from LongComic returned to Download folder with books visible and offstage Picker no longer consumed Reader back.
- Docs synced: README, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V143, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, review-findings-v14, spec trio and snapshot.

## Open loops recorded under D370
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.3. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.3.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
