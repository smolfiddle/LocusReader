# HANDOFF — v1.4.5 maintenance release under D379

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 44, D1–D380, 0 OPEN, 1032 single-claim ACs
Contract hash: `92d01696ed9c5627a6da64f4339cc3e1da48936d149f8de88f99ef4abf1e5ce9`
Release: `v1.4.5`, versionCode 12, APK SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`, size 79021576 bytes, package `dev.smolfiddle.locusreader`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.5/locus-reader-1.4.5.apk`, `locus-reader-1.4.5-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.5
Baseline pin: v1.4.4 commit `adfd768` (FROZEN rev 42, 1021 ACs, APK SHA-256 `f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049`, package `dev.jjjarder.locusreader`).

## State
- v1.4.5 maintenance release under D379 implements D378–D380: Android package identity renamed to `dev.smolfiddle.locusreader` across namespace, `applicationId`, Kotlin source packages and imports, JNI shim class and native symbols, ProGuard keep rules, license notices, tooling, docs, and spec DC-1 while the Dart package name remains `locus_reader`. There are no reading behavior changes. Because the application ID changed, v1.4.5 installs alongside v1.4.4 instead of updating it in place.
- Automated verification: 14-gate sweep PASS, 137 Flutter tests, 46 JVM tests, zero analyzer issues, zero secret findings, spec verifiers PASS, 1032 ACs accounted, signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.5, versionCode 12, package `dev.smolfiddle.locusreader`, no INTERNET, notices parity.
- API 36 emulator receipts: signed v1.4.5 release APK installed and launched as `dev.smolfiddle.locusreader` showing the clean first-run Picker home. Earlier v1.4.4 receipts remain recorded for reading, Picker, settings, logo, progress, and cover behavior. Emulator and Gradle daemons stopped afterward.
- Docs synced: README with v1.4.5 maintenance state, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V145, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, spec trio, and snapshot.

## Open loops recorded under D379
- Physical Tecno Spark 30C acceptance remains pending.
- Full 39-file real browsing corpus gate not rerun on v1.4.5. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.5.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
