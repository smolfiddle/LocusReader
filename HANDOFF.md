# HANDOFF — v1.4.0 released under D353

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 38, D1–D353, 0 OPEN, 926 single-claim ACs
Contract hash: `3384b4b88887c59d996e2408ecba80b8563fea2e379210eb501f636c66282150`
Release: `v1.4.0`, versionCode 7, APK SHA-256 `df500d2bcdc80f5abdea2bbb4d563f1480ab4da6b1d91110a5ff4886fcc6f4c3`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.4.0/locus-reader-1.4.0.apk`, `locus-reader-1.4.0-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.
Release URL: https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.0
Baseline pin: v1.3.0 commit `13d4d5b` (FROZEN rev 36, 698 ACs).

## State
- v1.4.0 released under D353 after green 14-gate sweep, spec verifiers, 926/926 AC coverage, 109 Flutter tests, 42 JVM tests, and signing gate PASS for v1/v2/v3 pinned certificate, versionName 1.4.0, versionCode 7, no INTERNET, notices parity.
- Features: Tap and Scroll/Swipe reading modes with global persistence; bounded three-entry in-memory Tap prefetch cache; continuous vertical paged and text lists; full-bleed Reader; EPUB cover drag scroll, eager WebView gestures, screenful snap and view-scoped reading mode; Dark Platinum tokens; zoom overlay and bokeh removal; unified 48dp square bevel controls; square bevel Format handler switches and Reading theme tiles; full-width Settings actions; two-segment red X and green check confirm bars; real-name pinned folders with `pinned_folders` library.db v4, root unpin cascade, export omission, and V14 frozen bridge methods; revised About, Privacy, Diagnostics; HEIC and HEIF image folders.
- Spec revision 38 adds AC-925 versionName 1.4.0 and AC-926 versionCode 7 under D353, with cold review ledger `spec/review-findings-v14.md` closed with no blockers or majors.
- Docs synced: README, AGENTS, HANDOFF, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V14-INTERFACES, V14-VERIFICATION, RELEASE-NOTES-V14, RELEASE-NOTES, RELEASE-CANDIDATE, ADR 0005, review ledger.

## Open loops recorded under D353
- Emulator and physical Tecno Spark 30C acceptance for v1.4.0 incomplete. Two constrained emulator attempts were aborted (host OOM, then low-memory single-core AVD system ANR), and the Oracle will install the release on the phone with gh. Phone checks still needed for EPUB cover drag scrolling, reading-mode feel, OEM All files access, and pinned folder naming.
- Full 39-file real browsing corpus gate not rerun on v1.4.0. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped ac-runner device flows not rerun on v1.4.0.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
- Release signing material stays outside the repo at `~/.locus-signing/` with backup at `~/Desktop/LocusReader-Signing-Backup/`.
