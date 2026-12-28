# HANDOFF — v1.5.0 release under D387

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 45, D1–D388, 0 OPEN, 1076 single-claim ACs
Contract hash: `31a8a882c906ecb71d8ab007f440dd5e6fc5233e43ba3559f8447cb639ff812a`
Release: `v1.5.0`, versionCode 13, APK SHA-256 `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b`, size 79201650 bytes, package `dev.smolfiddle.locusreader`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.5.0/locus-reader-1.5.0.apk`, `locus-reader-1.5.0-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.0
Baseline pin: v1.4.5 commit `4ad1bdd` (FROZEN rev 44, 1032 ACs, APK SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`).

## State
- v1.5.0 feature release under D387 implements D381–D388: persisted file-picker List and Grid views with Name, Type, Size, Last Modified sorting, Ascending/Descending, and Folder First; Settings area 5 Recently read switch default ON with home list hiding and new-recording stop while preserving history, plus home Clear recent books when enabled or history exists; Light retro Platinum default with stored choices preserved; Reader text top system inset plus 16dp for text formats including native EPUB while images remain full-bleed; 512 KiB inline Base64 safe ceiling with bounded GET_PAGE; and broad audit hardening across intents, SAF root grants, folder_grant persistence, session cleanup, persisted grant release, diagnostics, EPUB reuse/deflate/locking, image folders, search, scrubber semantics, dialogs, and sheet depth.
- Automated verification: 14-gate sweep PASS, 152 Flutter tests, 47 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1076 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.5.0, versionCode 13, package `dev.smolfiddle.locusreader`, no INTERNET, notices parity.
- API 36 emulator receipts: signed v1.5.0 APK installed over v1.4.5. Light retro Platinum default confirmed. File manager LocusCorpus showed List/Grid toggles, Sort & view summary, and full sort sheet options. Note.txt and Tearmoon EPUB showed readable top spacing below status bar and toolbar-coupled progress scrubber. Settings showed Light selected and Recently read toggle; disabling hid home recents while Clear recent books stayed visible because history existed. Screenshots captured as docs/images/v15-*.png. Emulator and Gradle daemons stopped afterward.
- Docs synced: README with current v1.5.0 features and v15 screenshots, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V15-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V150, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, spec trio, and snapshot.

## Open loops recorded under D387
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.5.0. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.5.0.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
