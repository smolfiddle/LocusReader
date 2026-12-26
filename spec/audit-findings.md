# Stage 4 Audit Findings (gate-check-ready, non-normative)

| id | class | author | gate | evidence | decision |
|---|---|---|---|---|---|
| AUDIT-1-01 | Omission | audit-1 | A deterministic test (instrumented seekable-fixture edit checkpoint) | LocusPlugin.kt:558-577,291-307: no external-edit hash checkpoint on open/page-turn; breaks D37/D68/D79, AC-41, AC-42 | fix |
| AUDIT-1-02 | Omission | audit-1 | Stage 7 acceptance walk (disabled-format VIEW intent) | LocusPlugin.kt:211,227 pushes onIntentRejected/onIntentError on locus/bridge; lib/app.dart:39-52 only listens on locus/intents; breaks D8/D58, AC-57, AC-98, AC-48 | fix |
| AUDIT-1-03 | Omission | audit-1 | A deterministic test (Settings cap + >cap Tier 3 stream) | lib/app.dart:426-430 cap local only; ChunkWriter.kt:22 hard-coded 256 MB; breaks D9/D35, AC-8, AC-10 | fix |
| AUDIT-1-04 | Omission | audit-1 | A deterministic test (Tier 3 beyond-cap page jump) | LocusPlugin.kt:294-306 returns blank page with notice instead of aborting; reader_screen.dart:107-121 overwrites display and progress; breaks D77/D84/D22, AC-25, AC-120 | fix |
| AUDIT-1-05 | Concurrency or race | audit-1 | A deterministic test (slow Tier 3 re-pick vs full-content SHA-256) | ChunkResolver.kt:23-26 partial size(); LocusPlugin.kt:559-565,794-806 hashes prefix as books.id; breaks D21/D57/D90, AC-27, AC-123 | fix |
| AUDIT-1-06 | Concurrency or race | audit-1 | A deterministic test (two concurrent Tier 3 sessions, close one) | LocusPlugin.kt:66,591-611,718-719 global watcherGeneration aborts B when A closes; breaks D13/D57, AC-27 | fix |
| AUDIT-1-07 | Omission | audit-1 | A deterministic test (injected failure in migrateEditedSource during reload) | LocusPlugin.kt:699-715, LibraryDb.kt:319-378: two separate transactions, second can fail after first commits; breaks D85/D65, AC-42 | fix |
| AUDIT-1-08 | Omission | audit-1 | Stage 7 acceptance walk (two same-name incomplete rows + re-pick) | LocusPlugin.kt:670-697 silent firstOrNull candidate; no confirmation; breaks D83/D90, AC-29, AC-91, AC-123 | fix |
| AUDIT-1-09 | Omission | audit-1 | A deterministic test (slow non-seekable CBZ stream) | SourceAdapters.kt:39,107-108 ZipFile over partial ChunkResolver.size() fails EOCD; breaks D56/D12/D35, AC-21, AC-22 | fix |
| AUDIT-1-10 | Environment OOM | audit-1 | A deterministic test (crafted RAR decompress bomb) | ArchiveRenderer.kt:78-93 unbounded ByteArrayOutputStream before bound check; breaks D33/D65, AC-110, AC-47 | fix |
| AUDIT-1-11 | Omission | audit-1 | A deterministic test (Tier 3 PDF page past retained cap) | PdfiumBridge.kt:100-132 never takes failure on -1 dims; breaks D53/D77/D82, §4 cache-cap rows | fix |
| AUDIT-1-12 | Omission | audit-1 | Stage 7 acceptance walk (reopen EPUB/TXT at stored locator and tap CFI TOC) | reader_screen.dart:42-46,206-219 ignores open.locator and refuses non-numeric CFI; PageRenderer.pageForLocator unused; breaks D20/D71/D7, AC-33, AC-35 | fix |
| AUDIT-1-13 | Harness complacency | audit-1 | A deterministic test (real TierSelector.select and handleIntent rejection) | TierAndChunkMathTest.kt:23-27 only checks enum order; bridge_test.dart:325-367 bypasses handleIntent; breaks D73/D86/D58/D49, AC-88, AC-98, AC-101 | fix |
| AUDIT-1-14 | Omission | audit-1 | A deterministic test (rejected archive then list cacheDir) | LocusPlugin.kt:514-522 no try/finally close on validation failure; leaks PFD/session.db; breaks D11/D65, AC-5, AC-47 | fix |
| AUDIT-1-15 | Over-strict validation | audit-1 | A deterministic test (root tree grant tree/primary: with child primary:book.pdf) | LocusPlugin.kt:456 requires root + '/' prefix; PersistentSource.kt:81-82 allows root without slash; breaks D73/D61, AC-88 | fix |
| AUDIT-1-16 | Omission | audit-1 | A deterministic test (reload shortened source returning pageCount == -1) | LibraryDb.kt:327,352,442 skip clamp when bound -1; breaks D85, AC-90 | defer |
| AUDIT-1-17 | Unclassified | audit-1 | Stage 7 acceptance walk (VIEW intent with null MIME and empty display name) | FormatDetector.kt:11-16 returns image_folder for blank MIME+name; breaks D17/D45, AC-99 | defer |
| SEC-01 | Omission | audit-security | Stage 7 acceptance walk (AC-110) | ArchiveRenderer.kt:78-93 unbounded CBR extraction; breaks D33, AC-110 | fix |
| SEC-02 | Omission | audit-security | Stage 6 release signing gate | android/app/build.gradle.kts:29-33 release uses debug signingConfig; breaks D46 and signing provenance | fix |
| SEC-03 | Omission | audit-security | Stage 9 settings check (secret scanning) | tool/secret_audit.py:16-23 skips spec/ and evidence/ tracked files; breaks D31, AC-102 | fix |
| SEC-04 | Omission | audit-security | Stage 9 settings check (Dependabot) | junrar 8.1.1 has advisories patched in 8.1.2; breaks D62/D80 supply-chain hygiene | defer |
| SEC-05 | Omission | audit-security | Stage 9 settings check (branch protection, Dependabot) | ci.yml uses mutable action tags; no Gradle dependency-verification metadata; breaks security-axis §2 | defer |
| SEC-06 | Omission | audit-security | Stage 7 abuse-case PDF flow | pdfium_shim.cpp:129-140 GetByteArrayRegion without bounds/exception check; breaks D87 | fix |
| SEC-07 | Omission | audit-security | Stage 7 abuse-case EPUB XML flow | EpubRenderer.kt:279-296 XXE setFeature failures swallowed; breaks D33 | fix |
| SEC-08 | Omission | audit-security | Stage 7 acceptance walk (AC-59) | LocusPlugin.kt:253-260 persists tree URI even when takePersistableUriPermission fails; breaks D64, AC-59 | fix |
| DOC-1 | Omission | audit-docs | D95 amendment coherence gate | lib/app.dart:18, LocusPlugin.kt:161 locus/intents vs spec §5.1/D95 and docs/ARCHITECTURE.md single channel; breaks §5.1 | fix |
| DOC-2 | Labeling or UX drift | audit-docs | Settings→platform capability gate | lib/app.dart:426-430 local-only cache cap; docs claim configurable cap; breaks D9/D35, AC-8, AC-10 | fix |
| DOC-3 | Stale source metadata | audit-docs | Stage 2 receipt reconciliation gate | README.md:67-69 says sweep not run, contradicting HANDOFF.md/BUILD-TIME.md; breaks AC-83/101/102 | fix |
| DOC-4 | Stale source metadata | audit-docs | Contract-hash verification gate | HANDOFF.md:4-6 said D1–D94 rev 6 while hash was rev 7/8; AGENTS.md:5, ADRs, work-order stale ranges. Closed: `HANDOFF.md` and all three ADRs record FROZEN rev 18, D1–D163, 176 ACs with current `spec/spec.md` / `spec/decisions.md` hashes; `AGENTS.md:5` and `tool/work-order.md` are harness-owned | closed |
| DOC-5 | Harness complacency | audit-docs | Build-time arithmetic gate | docs/BUILD-TIME.md:50 "95 entries D1..D94 at freeze" impossible | fix |
| DOC-6 | Unclassified | audit-docs | Canonical prose dedup gate (DC-6 / AC-115) | docs/ARCHITECTURE.md:190-193 vs FORMATS.md:60-62; ARCHITECTURE.md:98-101 vs PRIVACY.md:26-30 duplicated paragraphs | fix |
| DOC-7 | Stale source metadata | audit-docs | Architecture diagram module-name gate | spec §5 diagram and docs/ARCHITECTURE.md:17 name EpubWebViewLoader/ArchiveBridge instead of EpubRenderer/ArchiveRenderer | fix |
| DOC-8 | Unclassified | audit-docs | Decision citation range gate (D1–D96) | Code comments cite AC numbers as D<nn> (LibraryDb.kt:95 etc.); breaks AGENTS.md citation rule | fix |
| DOC-9 | Labeling or UX drift | audit-docs | Feature-doc surface entry gate (AC-71) | docs/features/settings/README.md:3 claims Settings reachable from reader toolbar; only sheet is | fix |

## Contract navigation (SPOT-22)

`spec/spec.md` §6 (Locked Decisions Log) records the D1–D93 baseline; amendment
decisions D94–D163 live in `spec/decisions.md`. The 176 single-claim ACs remain
in `spec/spec.md` §7. `spec/spec.md` was not edited to add this pointer.

## Deferral rationale (Oracle-owned scope decisions recorded in build-time log)

- AUDIT-1-16: reload of a source whose `pageCount == -1` (cache-cap failure) skips numeric locator clamping; deferred because the source cannot be rendered under the cap anyway, so no valid page index exists to clamp to. Revisit if capped partial PDF rendering is added.
- SEC-04: `junrar 8.1.1` has advisories patched in 8.1.2; deferred until 8.1.2 compatibility and UnRAR notice parity are verified, because current callers avoid both affected paths (synchronous in-memory extraction, no link extraction).
- SEC-05: mutable GitHub Action tags and Gradle dependency-verification metadata; deferred to Stage 9 release hardening because CI is not pushed before acceptance (D69) and SHA pinning requires network-verified action digests on a CI host.
