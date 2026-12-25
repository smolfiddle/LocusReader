# Locus Reader — Decision Log

Project: Locus Reader
Started: 2026-12-26
Skill version: 0.10.0
Lane: Greenfield
Completeness history: 94% (round 1) → 100% (round 2) → 100% (round 3) → 100% (round 4) → 100% (round 5) → 100% (round 6) → 100% (round 7) → 100% (round 8)

Status: FROZEN
Decisions: 99 total, 0 OPEN

## Round 0 — Seed (idea.md) and standing taxonomy

- D1 [INFERRED] Identity is a viewer, not a library: no import, no folder scan, no cover grid, no library folder — source: seed (idea.md §2, §9, §11), round 0
- D2 [INFERRED] Structural no-copy guarantee: the source is opened read-only, no code path creates a persistent copy, and book bytes live only in a disposable session.db in cacheDir — source: seed (idea.md §3, §13), round 0
- D3 [INFERRED] Two strictly separated databases: library.db (permanent, metadata only) and session.db (cache, chunked bytes, deleted on close) — source: seed (idea.md §4.1, §6, §8), round 0
- D4 [INFERRED] Three-tier byte-source pipeline chosen automatically: Direct in-place seekable fd, Persistent folder grant, Temporary SQLite chunk buffer — source: seed (idea.md §4.2, §5), round 0
- D5 [INFERRED] Shared SeekableSource interface (`read(offset, length)`, `size()`) implemented by DirectSource, PersistentSource and ChunkResolver; format parsers are tier-agnostic — source: seed (idea.md §4.3), round 0
- D6 [INFERRED] Progressive opening uses a producer-consumer pipeline: background ChunkWriter writes 4 MB chunk rows into session.db; ChunkResolver blocks until the requested chunk exists — source: seed (idea.md §6, §7), round 0
- D7 [INFERRED] library.db holds books (SHA-256 id, last_uri, folder_grant, format, title, size, mtime, progress, locator, last_opened), bookmarks and annotations; no book bytes — source: seed (idea.md §8), round 0
- D8 [INFERRED] Four UI surfaces: Picker/Recents, Reader, Settings, one-time dismissible First-run banner; primary entry is a VIEW intent from a file manager, secondary entry is ACTION_OPEN_DOCUMENT — source: seed (idea.md §9), round 0
- D9 [INFERRED] Settings has exactly six areas: folder grants, format handlers, reading theme, cache size cap (default 256 MB), clear recent books, about/privacy; deliberately no import-folder setting — source: seed (idea.md §9.3), round 0
- D10 [INFERRED] Non-goals: no import button, no accumulating library folder, no auto-scan, no cloud sync of content, no DRM decryption, no cover grid on launch, no multiple launcher icons, no copy-to-internal-storage — source: seed (idea.md §11), round 0
- D11 [INFERRED] Session cleanup has three independent triggers: explicit delete on close, stale `session_*.db` sweep on app start, OS cache eviction via onTrimMemory — source: seed (idea.md §6), round 0
- D12 [INFERRED] Progressive behavior by format: CBZ/CBR and linearized PDF progressive; EPUB requires the central directory; non-linearized PDF needs a full buffer; TXT/HTML/Markdown trivial — source: seed (idea.md §7.1), round 0
- D13 [INFERRED] Non-seekable opens use a session UUID rather than a content hash; the SHA-256 identity is backfilled into library.db after streaming completes — source: seed (idea.md §5.2, §7), round 0
- D14 [INHERITED] Ten software concern groups with fixed meter weights (1.4 … 0.7) govern the completeness meter — source: references/question-taxonomy.md, round 0

## Round 1 — Q1 to Q30

- D15 [DELEGATED] Flutter 3.41 + Kotlin platform channel is the implementation stack — source: Q1, round 1 (expert default: TAM's driver-tested Android path, toolchain installed)
- D16 [DELEGATED] Minimum Android API 30 (Android 11) — source: Q2, round 1 (expert default: matches the Scoped Storage premise)
- D17 [DELEGATED] v1 format scope is P0 core: EPUB, PDF, CBZ, CBR, TXT/HTML/Markdown — source: Q3, round 1 (expert default: coherent shippable v1)
- D18 [DELEGATED] EPUB rendering uses an Android WebView fed by a virtual asset loader over SeekableSource — source: Q4, round 1 (expert default: reflowable XHTML/CSS without copying)
- D19 [DELEGATED] PDF rendering uses MuPDF via JNI over SeekableSource — source: Q5, round 1 (expert default: named in the concept)
- D20 [DELEGATED] EPUB progress locator is CFI — source: Q6, round 1 (expert default: precise and portable)
- D21 [DELEGATED] Book identity is SHA-256 of full file content — source: Q7, round 1 (expert default: exact content identity)
- D22 [DELEGATED] library.db uses SQLite with versioned schema migrations and a tested upgrade path — source: Q8, round 1 (expert default: preserves progress safely)
- D23 [DELEGATED] Primary success criterion is source-file byte integrity and zero persistent duplicates — source: Q9, round 1 (expert default: the defining promise)
- D24 [DELEGATED] Page-turn interaction is tap left/right edges plus horizontal swipe — source: Q10, round 1 (expert default: natural on touch)
- D25 [DELEGATED] Reading theme follows system day/night with sepia selectable — source: Q11, round 1 (expert default: respects device setting)
- D26 [DELEGATED] v1 annotation features are bookmarks, highlights and notes — source: Q12, round 1 (expert default: matches the concept's schema)
- D27 [DELEGATED] App has no INTERNET permission and is fully offline — source: Q13, round 1 (expert default: strongest privacy)
- D28 [DELEGATED] library.db is excluded from Android Auto Backup — source: Q14, round 1 (expert default: reading history stays on device)
- D29 [DELEGATED] Settings offers export of recent metadata as JSON plus Clear recent books — source: Q15, round 1 (expert default: user owns metadata)
- D30 [DELEGATED] Recently read rows show title, format and progress only; file path hidden by default — source: Q16, round 1 (expert default: no path leakage)
- D31 [DELEGATED] App stores no secrets — source: Q17, round 1 (expert default: no accounts, no DRM, no sync)
- D32 [DELEGATED] Source is opened as read-only ParcelFileDescriptor mode "r" with no write code path anywhere — source: Q18, round 1 (expert default: structural no-modify guarantee)
- D33 [DELEGATED] Untrusted book input is validated for archive entry counts, sizes and paths and parsed in a bounded worker — source: Q19, round 1 (expert default: resists ZIP bombs and malformed files)
- D34 [DELEGATED] A Recently read entry whose URI is no longer grantable keeps its metadata and offers "Re-pick file" to re-link by content hash — source: Q20, round 1 (expert default: hash identity survives moves)
- D35 [DELEGATED] When Tier 3 streaming would exceed the 256 MB cache cap, buffering stops at the cap, readable pages stay, and a bounded-cache notice is shown — source: Q21, round 1 (expert default: bounds disk usage)
- D36 [DELEGATED] Launching with no VIEW intent and no recents shows the Picker/Recents empty state with "Pick a file" and the file-manager hint — source: Q22, round 1 (expert default: explains the primary flow)
- D37 [DELEGATED] External modification of an open source is detected via content hash and offers a reload — source: Q23, round 1 (expert default: prevents stale reads)
- D38 [DELEGATED] Tier 2 persistent folder grant (ACTION_OPEN_DOCUMENT_TREE) is included in v1 — source: Q24, round 1 (expert default: matches the concept's three tiers)
- D39 [DELEGATED] CBR support covers RAR4 + RAR5 via Junrar in v1 — source: Q25, round 1 (expert default: full CBZ/CBR parity)
- D40 [DELEGATED] If the source is deleted while open, buffered pages stay readable under a "source unavailable" banner — source: Q26, round 1 (expert default: graceful degradation)
- D41 [DELEGATED] Four surfaces exactly; TOC and reader controls appear as sheets — source: Q27, round 1 (expert default: viewer identity)
- D42 [DELEGATED] Accessibility baseline: TalkBack labels, ≥48dp touch targets, dynamic type support — source: Q28, round 1 (expert default: inclusive reader)
- D43 [DELEGATED] Tier 1 open-to-page-1 target for a 500 MB CBZ on local SD card is ≤ 300 ms — source: Q29, round 1 (expert default: concept's latency budget)
- D44 [DECIDED] Failures leave a local-only diagnostic log viewable in Settings with no network — source: Q30, round 1 (Oracle: "a is good"); inline note: "can you clarify how this app will do the folder pictures?" — queued as Q34, round 2

## Round 2 — Q34 to Q47

- D45 [DECIDED] Image-folder reading in place: a directory of loose image files may be opened as a paginated book from a granted tree URI, enumerating and decoding images via SAF with no copy — source: Q34, round 2 (clarifies Oracle's Q30 note on folder pictures)
- D46 [DELEGATED] v1 ships locally as a signed APK plus a VCS repo; no public release before Stage 9 acceptance — source: Q35, round 2 (expert default: TAM gate order)
- D47 [DECIDED] The app license is Apache-2.0 with third-party notices including the UnRAR license for Junrar — source: Q36, round 2 (Oracle asked "is this even a Apache 2.0 capable?"; enabled by D53)
- D48 [DELEGATED] Docs and code use a canonical docs/ tree (README, ARCHITECTURE, FORMATS, PRIVACY, ADRs) mirrored 1:1 with a feature-first lib/ tree and a single index — source: Q38, round 2 (expert default: one source of truth, no duplicated prose)
- D49 [DELEGATED] CI consists of a local sweep script plus a GitHub Actions workflow; no push before Stage 9 acceptance — source: Q39, round 2 (expert default: repeatable gates)
- D50 [DELEGATED] Acceptance evidence is ac-runner AC coverage/execution, uitap flows, numbered screenshots and golden fixtures — source: Q40, round 2 (expert default: receipts for every AC)
- D51 [DELEGATED] Format handlers in Settings are user-toggleable claimed MIME types and extensions with safe P0 defaults — source: Q41, round 2 (expert default: user controls intent claims)
- D52 [DELEGATED] Test books are deterministic generated fixtures with golden SHA-256 checksums, produced in tests and never committed as binaries — source: Q42, round 2 (expert default: reproducible, no binary bloat)
- D53 [DELEGATED] PDF rendering uses Pdfium (BSD-3-Clause/Apache-2.0) via SeekableSource callbacks, replacing MuPDF — source: Q43, round 2 (expert default: permissive stack enabling Apache-2.0; supersedes D19)
- D54 [DECIDED] The app is named "Locus Reader" and the working folder is renamed from WeebReader to LocusReader; Q45 and Q46 skipped style batches are superseded by the explicit Q47 choice — source: Q47, round 2 (Oracle: "(a) Locus Reader"; resolves Q37 naming preference)

## Round 3 — Cold spec review adjudication (amendments to D7, D9, D11, D12, D13, D29, D35, D37, D38, D40, D44, D45, D47, D48, D49, D51, D53)

- D55 [DECIDED] The no-copy guarantee means no new file containing book bytes outside `session.db`; app preferences, local diagnostic log and SQLite sidecar files are permitted — source: cold review B1, round 3 (narrows AC-2 so it is falsifiable)
- D56 [DECIDED] Progressive CBZ/CBR on Tier 3 requires tail-central-directory access; for purely sequential non-seekable sources, ZIP and non-linearized PDF need a full buffer bounded by the 256 MB cap, with no pages rendered when required bytes exceed the cap — source: cold review B2, round 3 (refines D12 for capped sequential streams)
- D57 [DECIDED] Decouple SHA-256 hashing from chunk retention: `ChunkWriter` reads to EOF and hashes all bytes even after the cache cap is reached, discarding chunks beyond the cap so identity backfill always completes — source: cold review B3, round 3 (refines D13 and D35)
- D58 [DECIDED] Manifest `<intent-filter>` claims are static safe P0 types; Settings format-handler toggles gate in-app `VIEW` handling and cannot alter OS Sharesheet visibility — source: cold review B4, round 3 (refines D51 and D41)
- D59 [DECIDED] The 1:1 docs/code mapping applies to feature directories (`docs/features/<feature>/` ↔ `lib/features/<feature>/`); root canonical prose (`README.md`, `ARCHITECTURE.md`, `FORMATS.md`, `PRIVACY.md`, `THIRD_PARTY_NOTICES.md`, `docs/adr/`) is explicitly exempt — source: cold review B5, round 3 (refines D48)
- D60 [DECIDED] Deleted-source degradation applies to Tier 3 only; for Tier 1/2 a deleted source produces an unrecoverable-source error on the next read while metadata and progress are retained — source: cold review B6, round 3 (refines D40)
- D61 [DECIDED] Tier 2 is a persistent tree grant enabling re-resolution of child documents and enumeration of image folders; seekability is probed first on each child PFD, image-folder enumeration is a tree service rather than a `SeekableSource`, and Tier 3 handles non-seekable child streams — source: cold review M1, round 3 (refines D4, D5, D38, D45)
- D62 [DECIDED] Apache-2.0 covers the app's own source only; Junrar is an UnRAR-licensed third-party exception, Pdfium is pinned to a specific BSD-3-Clause/Apache-2.0 artifact, and license notices are embedded as an APK asset and mirrored in `docs/THIRD_PARTY_NOTICES.md` — source: cold review M2, round 3 (refines D47 and D53)
- D63 [DECIDED] CBZ/ZIP reads use Apache Commons Compress `ZipFile` over a `SeekableByteChannel` adapter backed by `SeekableSource`; zip4j is not used because it requires a `File`/`RandomAccessFile` — source: cold review M3, round 3 (supersedes the concept's zip4j suggestion in idea.md §10)
- D64 [DECIDED] Settings "SD card access / folder grants" invokes `ACTION_OPEN_DOCUMENT_TREE`, persists the tree permission in `folder_grant`, and Picker/Recents offers "Open image folder" from that grant — source: cold review M4, round 3 (completes D38 and D45 entry flow)
- D65 [DECIDED] Archive validation completes before any `library.db` write; an invalid archive produces no `books`, `bookmarks`, or `annotations` row — source: cold review M5, round 3 (orders D33 before D22/D7)
- D66 [DECIDED] `onTrimMemory` deletes only closed or stale `session_*.db` files; an active Tier 3 session is never trimmed and is bounded by the 256 MB cap — source: cold review M6, round 3 (refines D11)
- D67 [DECIDED] `books` is keyed by `session_uuid` while a Tier 3 stream is incomplete with nullable `id` (SHA-256); hash completion backfills `id` and transactionally merges duplicate content-hash rows; incomplete metadata remains re-linkable via "Re-pick file" — source: cold review M7, round 3 (amends D7 and D13 schema identity)
- D68 [DECIDED] External-edit detection applies to seekable Tier 1/2 sources at open and page-turn checkpoints; Tier 3 streams are immutable once consumed and edits are detected on reopen — source: cold review M10, round 3 (refines D37)
- D69 [DECIDED] Pushing to a VCS remote for CI and any public release is a Stage 9 human gate; `tool/sweep.sh` is the local pre-push gate and `.github/workflows/ci.yml` runs on push/PR once that gate is opened — source: cold review M11, round 3 (clarifies D46 and D49)
- D70 [DECIDED] Settings has exactly six areas: metadata JSON export and Clear recent books belong to "clear recent books", and the local diagnostic log viewer belongs to "about / privacy" — source: cold review M12, round 3 (refines D9, D29, D44)
- D71 [DECIDED] Per-format locator types are CFI for EPUB, page index for PDF/CBZ/CBR/image folders, and character offset for TXT/HTML/Markdown — source: cold review m2, round 3 (extends D20 and D7)
- D72 [DECIDED] Pre-freeze abstract shown and confirmed by the Oracle prior to cold review disposition — source: pre-freeze abstract, round 3

## Round 4 — Cold spec review pass 2 adjudication (amendments to D4, D6, D12, D27, D34, D35, D37, D43, D53, D56, D61, D67, D68)

- D73 [DECIDED] Exact tier precedence: seekable descriptor without a tree grant → Tier 1 `DirectSource`; seekable child under a persistent tree grant → Tier 2 `PersistentSource`; non-seekable stream → Tier 3 `ChunkResolver` — source: cold review N1, round 4 (refines D4 and D61)
- D74 [DECIDED] Incomplete Tier 3 rows are matched on re-pick by `last_uri + size + mtime` (or by `id` once backfilled), then `id` is set to the re-picked file's SHA-256 — source: cold review N2, round 4 (refines D34 and D67)
- D75 [DECIDED] Hash backfill atomically re-keys `bookmarks` and `annotations` from `session_uuid` to `id` and merges duplicate `books` rows by `id`, preserving the latest progress and unioning bookmarks, highlights, and notes — source: cold review N3, round 4 (refines D67)
- D76 [DECIDED] Acceptance criteria are added for `ACTION_OPEN_DOCUMENT`, the Picker "Open image folder" control, once-only tier selection, the general bounded-cache notice, and "exactly six" Settings areas — source: cold review N4, round 4 (completes §3 coverage for D50 and D59)
- D77 [DECIDED] A `ChunkResolver` wait for a chunk beyond the retained cap aborts after 5 s with a "page beyond cache cap" notice while keeping the current page readable — source: cold review N5, round 4 (refines D6 and D35)
- D78 [DECIDED] Tier 3 is sequential-only; ranged-provider and HTTP-range progressive claims are removed, so no implicit fourth tier exists — source: cold review N6, round 4 (refines D12, D27, D56)
- D79 [DECIDED] External-edit hashing at seekable checkpoints is asynchronous and throttled to at most once per 5 s; "reload" re-keys metadata to the new SHA-256 through the D75 merge transaction — source: cold review N7, round 4 (refines D37 and D68)
- D80 [DECIDED] Pin `io.github.oothp:pdfium-android:1.9.5-beta01` with an app-owned `FPDF_LoadCustomDocument` JNI shim over `SeekableSource`, pin `org.apache.commons:commons-compress:1.28.0`, and set PT budgets to ≤150 ms 5 MB EPUB, ≤800 ms head-first Tier 3, and ≤2 s for hashing 500 MB locally — source: cold review N9/N10, round 4 (refines D43, D53, D62, D63)

## Round 5 — Cold spec review pass 3 adjudication (Oracle review extension; amendments to D32, D35, D65, D73, D74, D75, D77, D79, D80)

- D81 [DECIDED] Extend the cold review loop beyond 3 rounds to close remaining blockers and majors, per the Oracle's "spotless as possible" and "TAM it all" instruction — source: Oracle override, round 5
- D82 [DECIDED] `ChunkResolver` blocking applies only to chunks within the retained cap; an in-cap `ChunkWriter` stall or failure aborts after 10 s with a local "stream interrupted" error while keeping any displayed page readable — source: cold review N1, round 5 (refines D6, D35, D77)
- D83 [DECIDED] Re-pick matching for incomplete rows (NULL `id`) uses provider root and `display_name` with user confirmation after hashing the re-picked file; if no confident match exists, start a fresh row and leave the incomplete row untouched — source: cold review N2, round 5 (refines D34, D74)
- D84 [DECIDED] Post-cap abort and "stream interrupted" notices keep the current page readable only if a page is currently displayed; otherwise the error appears in the empty reader state — source: cold review N3, round 5 (refines D77)
- D85 [DECIDED] Reloading an externally edited source uses a distinct atomic re-key/migrate transaction: validate new bytes first (D65), then move `id`, `bookmarks`, and `annotations` from the old SHA-256 to the new one (merging via D75 if the new hash exists), and retain locators only if structure is unchanged or clamp them locally — source: cold review N4, round 5 (refines D75, D79)
- D86 [DECIDED] Acceptance criteria explicitly assert Tier 2 `PersistentSource` selection for a seekable child under a persistent tree grant and read-only `"r"` mode on Tier 2/3 sources — source: cold review N5, round 5 (completes coverage for D32 and D73)
- D87 [DECIDED] The app does not use `PdfiumCore` (hard-coded to `pread`); it ships an app-owned JNI shim linking `libpdfium.so` from the pinned AAR and implements `FPDF_FILEACCESS.m_GetBlock` over `SeekableSource.read` on a background worker — source: cold review N6, round 5 (refines D53, D80)

## Round 6 — Cold spec review pass 4 adjudication (amendments to D22, D44, D67, D75, D82, D83)

- D88 [DECIDED] A `books` row with NULL `id` offers "Re-pick file"/resume regardless of `last_uri` grantability; re-opening a matching source attaches the existing `session_uuid`, and backfill transactionally absorbs the incomplete row into any complete row sharing the new SHA-256 — source: cold review N1, round 6 (refines D67, D75, D83)
- D89 [DECIDED] AC-23 is qualified so an in-cap `ChunkResolver` block ends either when the chunk is written or when the 10 s in-cap stall abort fires — source: cold review N2, round 6 (refines D82)
- D90 [DECIDED] Every open populates `authority`, `display_name`, and nullable `provider_root` (tree root when known) plus `size` and `mtime` when the provider exposes them; re-pick matches by `id`, then `authority + display_name` with `size`/`mtime` corroboration and user disambiguation where available — source: cold review N3, round 6 (refines D83)
- D91 [DECIDED] Every acceptance criterion in §7 is split into a single-claim, individually falsifiable statement — source: cold review N4, round 6 (completes M9)
- D92 [DECIDED] Acceptance criteria explicitly verify the atomic page-turn transaction and rollback of `library.db` writes on failure — source: cold review N5, round 6 (completes §3.10.2 coverage for D22, D44)

## Round 7 — Cold spec review pass 5 adjudication

- D93 [DECIDED] Split residual two-claim ACs AC-29 and AC-48 into AC-29/AC-123 and AC-48/AC-124 so every AC is single-claim — source: cold review N1, round 7 (completes D91)

## Round 8 — Freeze Gate

- D94 [DECIDED] Freeze Gate passed: cold review loop closed with no blocker or major, 0 OPEN decisions, 124 single-claim ACs, and both `verify-spec-outputs.sh` and `spec-diff.py` PASS — source: freeze gate, round 8

## Amendment after freeze (Stage 2 spec query)

- D95 [DECIDED] Amend §5.4 to name root `README.md` as the single documentation index (aligning with §3.10.1, DC-6, AC-79, D59) and §5 diagram to name the single `MethodChannel("locus/bridge")` (aligning with §5.1 and the frozen channel contract) — source: Stage 2 spec query from docs proposer G, round 9

## Amendment after freeze (Stage 6 packaging discovery)

- D96 [DECIDED] Amend §3.5.2, §5.7 and DC-13 to name `libmodpdfium.so` (the actual native library shipped by `io.github.oothp:pdfium-android:1.9.5-beta01`, with `libpdfium.so` fallback) instead of `libpdfium.so`; also remove Flutter's generated INTERNET permission from `src/debug/AndroidManifest.xml` and `src/profile/AndroidManifest.xml` so D27/AC-49 hold for all build variants — source: Stage 6 APK inspection (`aapt dump permissions`, `unzip -l`), round 10

## Amendment after freeze (Stage 4 audit coherence)

- D97 [DECIDED] Amend §5 diagram to name the actual renderer modules `EpubRenderer`, `PdfiumBridge`, `ArchiveRenderer` (replacing `EpubWebViewLoader` and `ArchiveBridge`) — source: Stage 4 audit DOC-7, round 11

## Stage 7 recorded waiver (Oracle override, host capacity)

- D98 [DECIDED] Waive emulator flow execution for v1 acceptance on this host: `Medium_Phone_API_36.1` was SIGKILLed (exit 137, QEMU main loop hang) with ~1.8 GiB free RAM; repeating risks OOM. All 124 ACs are mapped in `spec/acceptance-flows.json` (`ac-runner.py coverage spec` PASS), 8 UI flows are preflight-validated but not device-executed, and 116 ACs are declared manual. Human device acceptance on a capable host remains a Stage 9 gate — source: Stage 7 host-capacity waiver, round 12

## Stage 7/8 device acceptance (D98 waiver superseded)

- D99 [DECIDED] After killing ~10 leaked `flutter_tester` processes (~1.2 GiB) and capping the AVD at 768 MiB RAM, device acceptance ran on `Medium_Phone_API_36.1` with `uitap.py`/`ac-runner.py`: 8/8 mapped flows PASS (clean app data), plus TXT, CBZ, EPUB, and PDF fixtures opened and rendered in place via `ACTION_OPEN_DOCUMENT`. Three real device-only defects were found and fixed: (1) picker timeout raised 120 s → 600 s (D36/D64), (2) Android-compatible EPUB XXE hardening (content-level DOCTYPE/ENTITY rejection + probed parser features, SEC-07), (3) `FPDF_GetPageSizeByIndex` `double*` ABI in the Pdfium JNI shim (D87/D96). D98 is superseded by this executed evidence — source: Stage 7/8 device run, round 13

