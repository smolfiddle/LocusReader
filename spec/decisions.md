# Locus Reader — Decision Log

Project: Locus Reader
Started: 2026-12-26
Skill version: 0.10.0
Lane: Greenfield → brownfield-extension (v1.1)
Completeness history: 94% (round 1) → 100% (round 2) → 100% (round 3) → 100% (round 4) → 100% (round 5) → 100% (round 6) → 100% (round 7) → 100% (round 8) → 100% (round 23) → 100% (round 24) → 100% (round 25) → 100% (round 1, v1.2 amendment) → 100% (round 2, v1.2 amendment) → 100% (round 3, v1.2 amendment) → 100% (round 1, v1.3 amendment)

Status: FROZEN
Decisions: 321 total, 0 OPEN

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

## UI/UX Extension Interview — Round 13 (baseline: FROZEN rev 11, D1–D99, commit 85285dc)

- D100 [INFERRED] Dark theme is the default on first launch; light mode remains toggleable — source: Oracle increment request, round 13
- D101 [DECIDED] Keep sepia as a third reading theme alongside dark and light (Q1 a) — source: Q1, round 13
- D102 [DECIDED] Theme switching available in Reader toolbar and Settings → Reading theme (Q2 a) — source: Q2, round 13
- D103 [DECIDED] Aesthetic core is a fusion of the four nostalgic references, resolved in D131 (Q3) — source: Q3, round 13
- D104 [DELEGATED] Dark base fused as midnight navy #0B1622 chrome with warm charcoal #161514 reading surface (Q4/Q32 a) — source: Q4 + Q32, rounds 13–14 (Aero night + paper calm)
- D105 [DECIDED] Reject fixed brand accent hues; accent color is user-configurable in Settings (Q5) — source: Q5, round 13
- D106 [DECIDED] Flat backdrop with 1px bevel frame (Q6 b) — source: Q6, round 13
- D107 [DELEGATED] Panels fused: matte 1px bevel panels for chrome, frosted glass with 1px bevel for notices only (Q7/Q31 b) — source: Q7 + Q31, rounds 13–14 (Platinum restraint + Aero glass accent)
- D108 [DECIDED] Primary buttons are 1px bevel rectangular buttons (Q8 b) — source: Q8, round 13
- D109 [DECIDED] 2px raised bevels on outer chrome (Q9 b) — source: Q9, round 13
- D110 [DECIDED] Soft bokeh only behind the empty state (Q10 d) — source: Q10, round 13
- D111 [DECIDED] UI chrome uses serif headings + humanist sans controls (Q11 c) — source: Q11, round 13
- D112 [DECIDED] Reading content keeps serif book face with adjustable size (Q12 a) — source: Q12, round 13
- D113 [DECIDED] Navy gradient title bar with left-aligned title (Q13 b) — source: Q13, round 13
- D114 [DECIDED] First-run banner is a framed notice panel with 1px bevel + gentle glass shine (Q14 a) — source: Q14, round 13
- D115 [DECIDED] Recents rows are inset list wells with 1px bevel separators and small format badge (Q15 a) — source: Q15, round 13
- D116 [DECIDED] Reader toolbar auto-hides after ~3 s and tap center toggles (Q16 a) — source: Q16, round 13
- D117 [DECIDED] Reader toolbar is pinstriped (Q17 d) — source: Q17, round 13
- D118 [DECIDED] Progress shown as bar + percentage in a framed badge (Q18 d) — source: Q18, round 13
- D119 [DELEGATED] Settings uses grouped beveled panels with pinstriped section headers (Q19/Q33 a) — source: Q19 + Q33, rounds 13–14 (aligns D109/D113/D117)
- D120 [DELEGATED] Settings controls are beveled checkboxes/radios + 1px bevel rectangular buttons (Q20/Q34 a) — source: Q20 + Q34, rounds 13–14 (aligns D108/D109)
- D121 [DELEGATED] Motion is 120–180 ms quiet fades + pressed-bevel inversion, no spring (Q21/Q35 a) — source: Q21 + Q35, rounds 13–14 (quiet nostalgia)
- D122 [DELEGATED] No tap sound effects (Q22/Q36 a) — source: Q22 + Q36, rounds 13–14 (silent reading)
- D123 [DELEGATED] Light mode is Platinum silver/white with navy gradient header + user accent (Q23/Q37 a) — source: Q23 + Q37, rounds 13–14 (aligns D109/D113/D105)
- D124 [DELEGATED] Sepia is warm parchment with 1px bronze bevels (Q24/Q38 a) — source: Q24 + Q38, rounds 13–14 (warm classic)
- D125 [DELEGATED] Icons are custom 2-tone glossy skeuomorphic with 1px outline (Q25/Q39 a) — source: Q25 + Q39, rounds 13–14 (best of both eras)
- D126 [DELEGATED] WCAG AA ≥4.5:1 text and ≥3:1 non-text; accent swatches constrained to AA-safe hues (Q26/Q40 a) — source: Q26 + Q40, rounds 13–14 (accessible nostalgia)
- D127 [DELEGATED] Ornament confined to chrome; reading page stays calm (Q27/Q41 a) — source: Q27 + Q41, rounds 13–14 (reading comfort)
- D128 [DELEGATED] Scope is visual restyle + dark default + accent setting only; no flow/surface additions (Q28/Q42 a) — source: Q28 + Q42, rounds 13–14 (preserves all 124 baseline ACs)

## UI/UX Extension Interview — Round 14 (fusion and delegations)

- D129 [DECIDED] Accent configuration is Settings → Appearance curated retro swatches with a sensible default per theme (Q29 a) — source: Q29, round 14
- D130 [DECIDED] Default accent before user choice is ice silver #B9C9D6 (Q30 a) — source: Q30, round 14
- D131 [DECIDED] Fusion direction is Platinum-first: 2px raised silver-charcoal chrome, pinstripes, restrained glass, soft bokeh in empty state only (Q31 b) — source: Q31, round 14
- D132 [DECIDED] Dark base is navy chrome #0B1622 + charcoal reading surface #161514 (Q32 a) — source: Q32, round 14
- D133 [DECIDED] Settings grouped beveled panels with pinstriped headers (Q33 a) — source: Q33, round 14
- D134 [DECIDED] Beveled checkboxes/radios + 1px bevel buttons (Q34 a) — source: Q34, round 14
- D135 [DECIDED] Quiet fades + pressed-bevel inversion (Q35 a) — source: Q35, round 14
- D136 [DECIDED] No tap sounds (Q36 a) — source: Q36, round 14
- D137 [DECIDED] Light mode Platinum silver/white + navy gradient header (Q37 a) — source: Q37, round 14
- D138 [DECIDED] Sepia warm parchment with 1px bronze bevels (Q38 a) — source: Q38, round 14
- D139 [DECIDED] 2-tone glossy skeuomorphic icons with 1px outline (Q39 a) — source: Q39, round 14
- D140 [DECIDED] Full WCAG AA + AA-safe accent swatches (Q40 a) — source: Q40, round 14
- D141 [DECIDED] Ornament confined to chrome (Q41 a) — source: Q41, round 14
- D142 [DECIDED] Visual restyle + dark default + accent setting only (Q42 a) — source: Q42, round 14
- D143 [DECIDED] In dark mode the reading page is warm charcoal #161514 distinct from navy chrome (Q43 a) — source: Q43, round 14
- D144 [DECIDED] Resolve Q31 vs Q5/Q30: adopt D131's Platinum-first *structural* language (2px raised chrome, pinstripes, restrained glass); its lavender example is superseded by user-configurable AA-safe accent swatches defaulting to ice silver (D105/D129/D130) — source: halt-and-resolve contradiction, round 14

## Cold Review of UI Amendment (D145–D153)

- D145 [DECIDED] Accent swatches live inside the existing Settings "reading theme" area; Settings remains exactly six areas (AC-73), so no seventh "Appearance" area is created (resolves A1 vs D9/D70/D129) — source: cold review A1, round 15 (supersedes "Settings → Appearance" wording in D129/DC-16/AC-128)
- D146 [DECIDED] Retire the system-follow branch of D25/AC-72: first launch with no saved preference is dark (D100) and does not track system night mode; AC-72 is retired and replaced by AC-125 (resolves A2) — source: cold review A2, round 15
- D147 [DECIDED] One global accent swatch preference persists across all three themes; each swatch defines an AA-safe shade per theme (dark vs light/sepia), so ice silver #B9C9D6 is the dark default and its AA-safe counterpart #3B5A70 applies on light and sepia (resolves A3) — source: cold review A3/A4, round 15 (refines D129/D130/D144)
- D148 [DECIDED] Enumerate four AA-safe accent swatches with per-theme hex values: Ice (dark #B9C9D6, light/sepia #3B5A70), Slate Blue (dark #8FC2E8, light/sepia #2C5F8A), Muted Lavender (dark #BDB4E8, light/sepia #6B5F9E), Warm Bronze (dark #E0B58A, light/sepia #8A5A2B); dark shades ≥9.4:1 and light/sepia shades ≥4.5:1 against their surfaces (resolves A4) — source: cold review A4, round 15
- D149 [DECIDED] Add a chrome/page separation border token #6E8291 with 4.57:1 contrast against both navy #0B1622 and charcoal #161514, making the dark page boundary distinct and AA-compliant (resolves A7) — source: cold review A7, round 15
- D150 [DECIDED] Header treatment per theme: navy gradient with left-aligned title in dark and light; bronze-bevel parchment header in sepia (resolves A8) — source: cold review A8, round 15 (qualifies D113)
- D151 [DECIDED] Scope of this amendment explicitly includes the ~3 s Reader toolbar auto-hide behavior (D116) as part of chrome restyle, in addition to visual tokens, dark default, and accent setting (resolves A9) — source: cold review A9, round 15 (refines D128/D142)
- D152 [DECIDED] Bevel hierarchy: 2px raised outer chrome frames (D109), 1px bevel inner backdrop frame (D106), 1px bevel buttons and matte panels (D108/D107); D131's "silver-charcoal chrome" refers to bevel highlight tones only, not surface color (resolves A10) — source: cold review A10, round 15
- D153 [DECIDED] All AC-125..AC-140 statements split into single-claim acceptance criteria (per D91) and every testable §3.12 rule receives at least one AC (resolves A5/A6) — source: cold review A5/A6, round 15

## Cold Review of UI Amendment Pass 2 (D154–D157)

- D154 [DECIDED] Retire AC-72 from active §7 acceptance criteria (superseded by D146/AC-125); keep a non-normative retired marker so baseline history remains auditable — source: cold review N1, round 16
- D155 [DECIDED] Define exact light and sepia surface/header tokens and header-specific AA-safe accent shades: light chrome #E6E9ED, light page #F5F7FA, light header #0A246A→#1F5E9C; sepia chrome #E8D9BE, sepia page #F3E7D1, sepia header #D9C3A0 with #8A5A2B bronze bevel; each swatch has a dark shade (≥9.4:1), a light-body shade (≥4.5:1 on light/sepia), and a light-header shade (≥7.7:1 on #0A246A) — source: cold review N2, round 16 (refines D123/D148)
- D156 [DECIDED] Split residual compound ACs AC-142, AC-143, AC-148, AC-165 into single claims (adding AC-174..AC-176) and retire AC-173 as already covered by AC-132, AC-133, and AC-134 — source: cold review N3, round 16 (completes D153)
- D157 [DECIDED] Qualify DC-14 header token per theme: navy gradient in dark and light, bronze-bevel parchment in sepia — source: cold review N4, round 16 (aligns DC-14 with D150)

## Acceptance numbering reconciliation (D158)

- D158 [DECIDED] Restore AC-72 and AC-173 as active single-claim ACs so ac-runner numbering stays sequential: AC-72 asserts dark launch even when system night mode is enabled (D100/D146); AC-173 asserts the light header gradient #0A246A→#1F5E9C (D155). Supersedes the retirement in D154 and the AC-173 retirement in D156 — source: ac-runner sequential numbering gate, round 17

## Verified contrast token table (D159, supersedes D148/D155 numeric claims)

- D159 [DECIDED] Enumerate verified AA-safe accent swatch shades per surface role (all ≥4.5:1 on intended surfaces): Ice (dark #B9C9D6, light/sepia body #2E4D63, light header #D9E7F2, sepia header #1F3A4D); Slate Blue (dark #8FC2E8, body #1F4E75, light header #C7E2F7, sepia header #1A3E5E); Muted Lavender (dark #BDB4E8, body #544785, light header #E0D9F7, sepia header #3D3363); Warm Bronze (dark #E0B58A, body #6B421C, light header #F3DEC2, sepia header #5A3616). Dark shades ≥9.4:1, body shades ≥4.69:1 on light/sepia chrome, page, and sepia header, light-header shades ≥4.92:1 across #0A246A→#1F5E9C, sepia-header shades ≥6.21:1 on #D9C3A0. Supersedes the incorrect thresholds in D155 and body shades in D148 — source: cold review N2 contrast recomputation, round 18

## Stage 8 Visual Polish Round (D160–D162)

- D160 [DECIDED] Generous breathing room across Reader, Picker/Recents, and Settings: unify shared toolbar-height/inset constants, ≥24dp clearance below system bars in both toolbar states, 12dp heading→content and 24dp between sections, 8–12dp between adjacent framed rows, 12–16dp bottom scroll padding, and aligned left columns — source: Oracle visual feedback + spacing audit S01–S19, round 19
- D161 [DECIDED] Slightly smaller airier serif reading face (16sp default, height 1.55, adjustable) with larger top margin, and clear typographic hierarchy: 20sp serif w600 app-bar headings, 18sp serif w600 section/banner titles, 13sp helper/description copy, 15–16sp w600 control titles — source: Oracle typography preference + density audit VP-01..VP-04/VP-11, round 19
- D162 [DECIDED] Remove doubled borders and crowded clusters: single bevel per section/notice, 8dp gaps between adjacent 48dp reader buttons, 3-column aligned toolbar grid, equal-width 2-column accent swatch tiles (reserved selection border), one indicator per format row, and dialog header/content alignment — source: density audit VP-05..VP-10/VP-12/VP-15/VP-18 + spacing audit, round 19

## Final Comprehensive UI/UX Diagnosis (D163)

- D163 [DECIDED] Adjudicate the 86 findings in `spec/final-diagnosis.md` (5 deconflicted read-only lenses over screenshots 09–17, code, accessibility, and docs): fix all blocker/high/medium defects and low-severity spotlessness items within the frozen scope (no new features or surfaces), including TalkBack page-turn actions, single-bevel chrome, unified type scale, AA state contrast, dialog tokenization, UX state gates, and stale-doc/dead-code cleanup — source: Stage 8 comprehensive diagnosis, round 20

## Stage 9 Public Release (D164)

- D164 [DECIDED] Oracle authorized public push to `smolfiddle/LocusReader` on GitHub (`Push it to smolfiddle gh`), overriding the local-only hold in D46/D69 for this release. Fixed CI (removed deprecated `android-actions/setup-android@v3`, tracked Gradle wrapper via `android/.gitignore` negations), added curated screenshots to README with a narrow `docs/images/` allowlist in the binary-fixture guard, pushed `main` and tag `v1.0.0` on the green commit `8cf460a`, and published the GitHub Release with description, topics, signed APK, SHA256SUMS, and evidence bundle. Downloaded APK SHA-256 verified against SHA256SUMS — source: Oracle release authorization, round 21

## Stage 8 Brownfield Fix: OEM APK Parse Error (D165)

Pre-freeze abstract shown, Oracle confirmed patch release v1.0.1 scope.
- D165 [DECIDED] The release APK MUST be signed with v1 JAR plus v2 and v3 APK Signature Schemes, verified with `apksigner verify --verbose --min-sdk-version 23` showing v1 true, v2 true, and v3 true and `META-INF/*.RSA` present, to address OEM installers such as Tecno HiOS that require JAR certificate entries. `--min-sdk-version 23` is the apksigner floor applied at signing and verification that forces v1 JAR generation and checking and does not alter D16's minSdk 30. No app behavior, UI, data model, permission, or dependency changes. F2 in `spec/fix-diagnosis-v1.0.1.md` is recorded as a deferred external harness hazard with a user-side size and SHA-256 check documented in the v1.0.1 release notes — source: Stage 8 diagnosis `spec/fix-diagnosis-v1.0.1.md` + Oracle forced-choice patch release confirmation, round 22
- D166 [DECIDED] Publish the signing fix as patch release `v1.0.1` (versionCode 3) on `smolfiddle/LocusReader`, explicitly overriding D46/D69 for this release, preserving the v1.0.0 tag and assets and the existing signer certificate SHA-256 `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`; the user re-test on the reported Tecno Spark 30C remains an open Stage 9 human gate — source: Oracle forced-choice release scope, round 22
- D167 [DECIDED] Adjudicate cold review pass 1 (F1-F8) on the D165/D166 amendment: split AC-177/178 into five single-claim ACs (AC-177..AC-181), amend §5.6 with the v1+v2+v3 signing MUST and D166 override, replace the v1+v2-only experiment receipt with the v1+v2+v3 receipt, cite concrete OEM signing sources and label the field root cause a hypothesis pending user re-test, add reproducible commands and the F2 download-integrity gate — source: cold spec reviewer pass 1 `spec/review-findings-v1.0.1.md`, round 22
- D168 [DECIDED] Adjudicate cold review pass 2 (N-1..N-3): bump frozen revision to 21, clarify that `--min-sdk-version 23` governs both apksigner signing and verification, append `unzip -l` and `apksigner verify --print-certs` commands plus device-spec URLs to the diagnosis, and freeze the amendment — source: cold spec reviewer pass 2 VERDICT READY TO FREEZE `spec/review-findings-v1.0.1.md`, round 22
- D169 [DECIDED] Generalize AC-177 from the literal filenames `META-INF/LOCUS.RSA` and `META-INF/LOCUS.SF` to the JAR certificate pattern `META-INF/*.RSA` and `META-INF/*.SF`, because AGP 8.11 emits `META-INF/CERT.SF` and `META-INF/CERT.RSA` while manual `apksigner` re-signing derives filenames from the key alias; the release gate `tool/verify-release-signing.sh` checks the pattern — source: first v1.0.1 build receipt `AC-177: v1 JAR certificate entries present`, round 22
- D170 [DECIDED] Adjudicate cold review pass 3 (G-1, G-2): label `LOCUS.SF`/`LOCUS.RSA` as experiment-specific alias-derived names in the diagnosis, add `tool/verify-release-signing.sh` and (D169) to §5.6, and freeze revision 23 — source: cold spec reviewer pass 3 VERDICT READY TO FREEZE `spec/review-findings-v1.0.1.md`, round 22

## v1.1 Extension Elicitation (D171+)

- D171 [INHERITED] Standing constraints from `AGENTS.md` and FROZEN `spec/spec.md` revision 23 (D1–D170, 181 ACs): no-copy invariant, `"r"`-only PFD, `SeekableSource`-only parsers, four surfaces, metadata-only `library.db`, no `INTERNET`, deterministic generated fixtures only, and human-owned gates — source: `AGENTS.md`, `spec/spec.md`, round 23
- D172 [INFERRED] Lane is `brownfield-extension` because the Oracle requested new behaviors and surfaces (native file picker, pinned folders, cover art, pinch zoom, page scrubber, continuous EPUB scroll) that supersede selected frozen decisions while retaining the no-copy invariant, "r"-only PFD (D32), D1 standing constraints, and D55 while retaining the pinned v1.0.1 baseline — source: Oracle request and `references/lanes.md`, round 23
- D173 [INFERRED] Grounded corpus facts from `/home/jjjarder/Desktop/LN-MANGA_ETC`: 39 files, 558 MB (19 EPUB, 15 PDF, 4 CBZ, 1 AZW3); 16 of 19 EPUBs contain `<!DOCTYPE` declarations rejected by `EpubRenderer.kt:330`, 834 of 4876 relative chapter asset references resolve against the wrong ZIP base, 2 of 4 CBZs contain WebP pages plus `ComicInfo.xml`, all EPUB OPF manifests and spines are intact, no archives are encrypted or corrupt — source: local read-only corpus inspection + 3 diagnostic subagents, round 23
- D174 [DELEGATED] Q3 option (a), add an in-app file browser alongside the existing system picker, with Oracle note "default might be confuse the user we need to pick one, but default is good"; superseded by D175 — source: Q3, round 23
- D175 [DECIDED] Q3b option (b), one in-app SAF file browser as the sole primary entry for both single books and image folders, removing the system DocumentsUI picker and superseding D174 and parts of D8/D36/D64; no path-to-URI trick, SAF URIs only — source: Q3b, round 23
- D176 [DELEGATED] Q1 option (a), absolute no-copy invariant: cover art, thumbnails, zoom tiles, and continuous EPUB HTML live only in memory or `session.db`, never as files or `library.db` columns; preserves D2/D55/AC-1 — source: Q1, round 23
- D177 [DELEGATED] Q2 option (a), one v1.1.0 brownfield-extension release with cold review, audit swarm, and corpus gate, because the scope adds behavior and surfaces — source: Q2, round 23
- D178 [DELEGATED] Q4 option (a), multiple pinned SAF tree grants in a metadata-only table excluded from Auto Backup, because the Oracle asked to pin folders — source: Q4, round 23
- D179 [DELEGATED] Q5 option (a), add a narrow directory/tree VIEW intent-filter so Material Files can hand folders to Locus, alongside the in-app browser — source: Q5, round 23
- D180 [DELEGATED] Q6 option (a), decode cover art on demand in memory only and never persist cover bytes, preserving D2/D55/AC-1 — source: Q6, round 23
- D181 [DELEGATED] Q7 option (a), Recently read rows with non-grantable URIs show no cover and offer Re-pick file by content hash, consistent with D34/D88/D90 — source: Q7, round 23
- D182 [DELEGATED] Q8 option (a), EPUB uses continuous vertical scroll across spine items with fine-grained CFI locator, because the Oracle called page-per-page reading bad — source: Q8, round 23
- D183 [DELEGATED] Q9 option (a), sequential in-memory spine loading through the virtual asset loader over SeekableSource, no extracted or merged on-disk copy — source: Q9, round 23
- D184 [DELEGATED] Q10 option (a), forward native WebView tap coordinates to the existing toolbar toggle, fixing AC-67/AC-147 without a new surface — source: Q10, round 23
- D185 [DELEGATED] Q11 option (a), make the existing framed progress bar an interactive scrubber, no thumbnail strip, keeping DC-2 and no-copy intact — source: Q11, round 23
- D186 [DELEGATED] Q12 option (a), pinch zoom on CBZ, PDF, and image folders only, EPUB keeps its text-size control — source: Q12, round 23
- D187 [DELEGATED] Q13 option (a), pan while zoomed, page turns at 1x, double-tap plus a button reset zoom — source: Q13, round 23
- D188 [DELEGATED] Q14 option (a), in-memory zoom transform plus bounded on-demand higher-resolution decode or PDF re-render, no on-disk tile cache — source: Q14, round 23
- D189 [DELEGATED] Q15 option (a), EPUB progress is chapter ordinal plus intra-chapter scroll fraction on a continuous 0.0 to 1.0 scale — source: Q15, round 23
- D190 [DELEGATED] Q16 option (a), defer library.db progress write until content hash resolves so Tier 3 reopen preserves saved progress — source: Q16, round 23
- D191 [DELEGATED] Q17 option (a), stored books.format fallback plus read-only magic sniffing, with grantability classified as GRANT_MISSING before UNSUPPORTED_FORMAT — source: Q17, round 23
- D192 [DELEGATED] Q18 option (a), strip benign internal DTD declarations in memory before XML parsing, keep external DTD and ENTITY fail-closed — source: Q18, round 23
- D193 [DELEGATED] Q19 option (a), decode WebP CBZ pages via Android ImageDecoder with bounded dimensions in memory, no PNG Base64 re-encode — source: Q19, round 23
- D194 [DELEGATED] Q20 option (a), keep one read-only Pdfium document open per session and close on session end — source: Q20, round 23
- D195 [DELEGATED] Q21 option (a), overlay loading indicator over a fixed-size page viewport so page-turn flicker cannot occur — source: Q21, round 23
- D196 [DELEGATED] Q22 option (a), full 39-file local black-box corpus gate with deterministic generated fixtures committed and zero user media committed — source: Q22, round 23
- D197 [DELEGATED] Q23 option (a), AZW3 out of scope for v1.1 with a clear unsupported-format message — source: Q23, round 23
- D198 [DELEGATED] Q24 option (a), stay inside the existing four surfaces plus Reader and Settings sheets, no fifth surface — source: Q24, round 23
- D199 [DELEGATED] Q29 option (a), full TalkBack parity for zoom and scrubber plus 48dp touch targets — source: Q29, round 23
- D200 [DELEGATED] Q30 option (a), keep the bounded Tier 3 buffer cap and show an actionable notice when exceeded — source: Q30, round 23
- D201 [DECIDED] Q31 pure taste, cover art is a small left thumbnail in Recently read rows — source: Q31, round 24
- D202 [DECIDED] Q32 pure taste, the interactive page scrubber lives inside the existing framed toolbar progress badge — source: Q32, round 24
- D203 [DECIDED] Q33 pure taste, the in-app file browser uses Platinum inset wells, 1px bevels, and a pinstripe header — source: Q33, round 24
- D204 [DELEGATED] Q34 option (a), pinned folders appear as a compact top row on Picker/Recents and Settings stays at six areas — source: Q34, round 24
- D205 [DELEGATED] Q35 option (a), the in-app browser lists supported formats and image folders and shows disabled P0 formats as dimmed with a reason — source: Q35, round 24
- D206 [DELEGATED] Q36 option (a), the folder Open With intent-filter claims only `vnd.android.document/directory` and tree URIs, never broad document or wildcard MIMEs — source: Q36, round 24
- D207 [DELEGATED] Q37 option (a), cover art decoding is bounded in memory with a timeout and skips on failure — source: Q37, round 24
- D208 [DELEGATED] Q38 option (a), maximum pinch zoom factor is 4x — source: Q38, round 24
- D209 [DECIDED] Question fixpoint reached after 39 forced-choice questions across 2 rounds with all ten concern areas resolved. Context completeness: 100%. Standalone pickers consolidated by D175 superseding D174 — source: Scribe meter, round 24
- D210 [DECIDED] Pre-freeze abstract shown, Oracle confirmed patch scope for v1.1.0 brownfield-extension — source: pre-freeze abstract, round 24
- D211 [DECIDED] Security correction superseding D192 option (a) wording: corpus inspection shows zero internal DTD subsets and zero ENTITY declarations, 292 bare `<!DOCTYPE html>` prologs and 322 `PUBLIC`/`SYSTEM` DTD identifiers in NCX/nav XML. EPUB XML parsing therefore rejects before parsing any `<!ENTITY` or DOCTYPE with an internal subset, removes only a standalone DOCTYPE prolog whole by one linear-time size-bounded pass with no DTD fetch or resolution, re-scans the stripped buffer and fails closed on any residual DOCTYPE, ENTITY, or undefined entity reference, and keeps entity expansion disabled, an empty EntityResolver, and a decode byte cap — source: security review D192-1 + D173 corpus facts, round 25
- D212 [DECIDED] Adjudicate cold spec review pass 1 (B-1..B-6, M-1..M-6, N-1..N-4): retire or qualify AC-61, AC-62, AC-112, AC-60, AC-150, AC-120, AC-68 and §3.1.3/§3.1.4/§3.4.2/§3.7.1/§4; split compound ACs per D91; pin numeric decode and zoom ceilings; parameterize the corpus gate with explicit PASS conditions; define in-app browser root acquisition; amend §4 error rows and §5.6 v1.1 signing inheritance — source: `spec/review-findings-v1.1.md`, round 25
- D213 [DECIDED] Adjudicate security review (D192-1, D180-1, D179-1, D183-1, D193-1, COHERENCE-1): apply D211 strip-and-reject algorithm, add the `session.db` exception to the cover no-copy AC, require read-permission verification and read-only flag persistence on incoming directory VIEW URIs and revoked pin pruning, bound the in-memory EPUB spine LRU and freeze WebView hardening, and unify image decode ceilings across CBZ, folders, and covers — source: `spec/review-findings-v1.1.md`, round 25
- D214 [DECIDED] Adjudicate cold review pass 2 (NEW-B1..NEW-B3, NEW-M1..NEW-M4, NEW-N1..NEW-N3): split remaining compound ACs to 92 single-claim ACs (AC-182..AC-273), amend §3.4.5 and retire AC-59, remove undefined SEC-07/D99 citation, define standalone DOCTYPE prolog including PUBLIC/SYSTEM identifiers, pin LRU 4 documents or 4 MB, 64 KiB prolog scan and 8 MB decode caps, correct D172 supersession list, and refresh §5.1 diagram — source: `spec/review-findings-v1.1.md`, round 25
- D215 [DECIDED] Adjudicate cold review pass 3 (NEW3-B1, NEW3-M1, NEW3-M2, NEW3-N1..NEW3-N4): split AC-260 and AC-271, retire redundant AC-150, restore the standalone content:// scheme AC, narrow §3.13.18 to WebP entries, correct D214 count and cosmetic drift, and freeze revision 25 — source: `spec/review-findings-v1.1.md`, round 25
- D216 [DECIDED] Finalize cold review pass 4 housekeeping: record the final v1.1 AC count as 94 single-claim ACs (AC-182..AC-275, 275 total, superseding the intermediate count in D214), point §3.13.6 to AC-150 retirement, append (D215) to §3.13.1 citations, and freeze revision 25 — source: cold spec reviewer pass 4 VERDICT READY TO FREEZE `spec/review-findings-v1.1.md`, round 25

## v1.1 Stress-Review Amendments (D217-D222)

- D217 [DELEGATED] Q40 option (a), enable WebView JavaScript only for a narrow trusted-origin scroll, CFI, and tap bridge while keeping blockNetworkLoads=true, no file or content access, Cache-Control: no-store, and a security re-review, because Android WebView has no public scroll listener with JS disabled — source: Q40, round 26
- D218 [DELEGATED] Q41 option (a), strip standalone DOCTYPE prologs and map standard XHTML named entities such as `&nbsp;` in memory without DTD fetch, keeping strict XML parsing for OPF and NCX metadata — source: Q41, round 26
- D219 [DELEGATED] Q42 option (a), the in-app browser enumerates pinned or granted tree subtrees while external single-document VIEW intents and Re-pick obtain one-off read grants without reintroducing the system DocumentsUI picker — source: Q42, round 26
- D220 [DELEGATED] Q43 option (a), raise the Pdfium JNI shim budget to 4096 px and 16 MP for on-demand zoom re-render with session-scoped handle ownership and per-handle failure capture — source: Q43, round 26
- D221 [DELEGATED] Q44 option (a), fix baseline Reader toolbar glyph contrast in v1.1 by resolving colors through LocusHeaderScope-aware accentOnHeader and AA-safe disabled shades — source: Q44, round 26
- D222 [DECIDED] Adjudicate five orthogonal stress lenses (feasibility, testability, accessibility/UX, privacy/no-copy, data migration) recorded in `spec/stress-findings-v1.1.md`: freeze the architectural, accessibility, no-copy, migration, and mechanical-gate contracts in §3.14 and AC-276..AC-320; defer baseline-only defects outside v1.1 scope to Stage 4 audit with recorded rationale — source: five read-only stress lenses, round 26
- D223 [DECIDED] Adjudicate final cold review F-1..F-7: split every compound stress AC into single claims (AC-276..AC-401, 401 total), pin 120 s per-file corpus timeout and 512 MB peak PSS cap, subordinate §3.14.3 entity mapping to §3.13.17 caps and re-scan with a fixed allowlist, add unnamed rule-to-AC mappings, and align D222 AC range and stress ledger mapping — source: final cold spec reviewer `spec/review-findings-v1.1.md`, round 26
- D224 [DECIDED] Final cold review housekeeping: D222 AC range is corrected append-only to AC-276..AC-401 (401 total), stress ledger AC pointers and T-20 deferral are refreshed to final §7 numbering, AC-288 is reduced to the entity-mapping ordering claim with caps covered by AC-248 and AC-254, and revision 27 is frozen — source: cold spec reviewer final disposition VERDICT READY TO FREEZE `spec/review-findings-v1.1.md`, round 26
- D225 [DECIDED] Editorial alignment from W10 documentation review: §3.4.5 says file paths are never displayed (matching AC-66 and canonical privacy prose) instead of "hidden by default"; no behavior change — source: Stage 2 W10 interface request, round 27
- D226 [DECIDED] Adjudicate Stage 4 correctness and security audit findings in `spec/audit-findings-v11.md`: fix 18 defects across EPUB bridge, CFI, base URL, PDF session, one-off Re-pick grant, reopen sniffing, revoked-pin pruning, legacy grant writes, progress conflict rule, image-folder classification, edge-tap pan, WebView cache deletion, log redaction, transient grant revocation, and cover decode bounds; defer AUD-13 mechanical AC kind with rationale (ac-runner schema forces manual until Stage 7 flow execution, while explicit gate fields and gate-receipts enforce mechanical coverage) and harness/device evidence gaps AUD-14/AUD-16 — source: Stage 4 audit swarm, round 28
- D227 [DECIDED] Adjudicate Stage 5 design swarm findings in `spec/design-findings-v11.md`: fix 22 UX and visual craft defects (Re-pick deadlock and race, image-folder row URI, initial EPUB blank flash, EPUB scrubber/TOC/restore CFI and baseHref, Settings and browser loading/error states, pull-to-refresh children, 48dp bevel recovery actions, WebView theme and adjustable serif size, scrubber AA contrast, card alignment, disabled icon, progress indicator tokens, beveled checkbox row, cover target size); defer 11 items with recorded rationale — source: Stage 5 design swarm, round 29
- D228 [DECIDED] Oracle authorized public release of v1.1.0 (`public release it`), overriding the D46/D69 local-only hold for this release. Published tag v1.1.0 and GitHub Release with signed APK `93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f`, SHA256SUMS, and evidence bundle after 14-gate sweep, 8/8 driver flows, and 39/39 corpus gate PASS — source: Oracle public release authorization, round 30
- D229 [INHERITED] Standing frozen constraints D1–D228 remain in force for the reader-architecture amendment: absolute no-copy, `"r"`-only PFD, `SeekableSource`-only parsers, metadata-only `library.db`, no `INTERNET`, four surfaces, dark default plus light/sepia and AA-safe accent, P0 formats, no DRM decryption, v1+v2+v3 signing with pinned cert — source: AGENTS.md and spec/spec.md FROZEN revision 31, setup round 0
- D230 [INFERRED] The user's statement that the UI/UX is good but the actual reader does not work pins the amendment's objective to the reading pipeline and content fidelity, with visual chrome and surface structure preserved — source: Oracle statement, setup round 0
- D231 [INFERRED] `smolfiddle/smoltome` is a reference for reader architecture and interaction patterns, not a literal storage architecture: its `.vault` copies and recompresses book bytes and therefore conflicts with D2/D32, while its OPF resolution, cover metadata discovery, infinite-scroll sentinel, position model, bookmarks, in-chapter search, typography, and gestures are candidates for adaptation — source: reference repo analysis, setup round 0
- D232 [DELEGATED] Q1 reader core architecture: option (a) unified ReadingModel over SeekableSource with format adapters feeding one presentation and progress pipeline, because shared defects get fixed once across all formats — source: Q1, round 1
- D233 [DELEGATED] Q2 derived chapter HTML storage: option (a) in memory only, never persisted outside session.db, because D2/D32 forbid book-byte copies and session.db already holds Tier 3 bytes — source: Q2, round 1
- D234 [DELEGATED] Q3 EPUB content representation: option (a) sanitized XHTML in memory preserving CSS, fonts, inline styles, and SVG covers, because the corpus has 26 CSS files, 22 fonts, 13 inline styles, and 10 SVG cover wrappers — source: Q3, round 1
- D235 [DELEGATED] Q4 EPUB rendering surface: option (a) Android WebView with hardened virtual asset loader and corrected index/CFI bridge, because it is the only surface that renders the corpus faithfully without copying bytes — source: Q4, round 1
- D236 [DELEGATED] Q5 cross-format unification depth: option (a) shared ReadingModel with format adapters producing an ordered span/page list and uniform progress, bookmarks, and error surfaces — source: Q5, round 1
- D237 [DELEGATED] Q6 reading position and locator model: option (a) (chapterOrdinal, intraFraction 0.0-1.0) for EPUB and pageIndex for PDF/CBZ/CBR/image folders with atomic single-transaction writes to library.db, preserving D189/D71 while fixing corruption — source: Q6, round 1
- D238 [DELEGATED] Q7 OPF and cover discovery: option (a) META-INF/container.xml rootfile first with fallback first .opf, OPF-relative manifest, EPUB2 meta name=cover plus EPUB3 properties=cover-image, because 9 of 19 covers have opaque filenames — source: Q7, round 1
- D239 [DELEGATED] Q8 XXE-safe XML policy: option (a) one linear-time pass stripping standalone DOCTYPE up to 64 KiB, reject internal subset or <!ENTITY, reject residual DOCTYPE, no external fetch, 8 MB decode cap, keeping D211 unchanged — source: Q8, round 1
- D240 [DELEGATED] Q9 named entity handling: option (a) map the full HTML4/XHTML named-entity set (~252 names) to numeric references before the fail-closed re-scan for OPF, NCX, and XHTML, because GATE vol 1 has 197 &nbsp; in XML-declared files and real books use &mdash;, &rsquo;, &hellip; — source: Q9, round 1
- D241 [DELEGATED] Q10 document-relative asset resolution: option (a) resolve each XHTML href relative to its own directory and manifest hrefs relative to the OPF directory with case-insensitive normalized ZIP index, because 2047 of 7715 refs use ../ — source: Q10, round 1
- D242 [DELEGATED] Q11 fine CFI generation: option (a) real spine-order CFI from the active chapter ordinal with zero-padded 5-digit fraction ticks (f05000) computed from the active section, never from whole-document scroll — source: Q11, round 1
- D243 [DELEGATED] Q12 diagnostic logging: option (a) bounded redacted ring buffer of fixed error codes and numeric fields only, no paths, URIs, titles, or entry names, keeping D44 — source: Q12, round 1
- D244 [DELEGATED] Q13 invalid or hostile chapter handling: option (a) reject only the offending chapter with a visible error card and keep the book openable, because one bad chapter should not block 954 spine items — source: Q13, round 1
- D245 [DELEGATED] Q14 missing or broken asset: option (a) record a bounded redacted error code, substitute a neutral placeholder, and keep the chapter readable — source: Q14, round 1
- D246 [DELEGATED] Q15 chapter and asset caching: option (a) bounded in-memory LRU of 4 spine documents or 4 MB HTML plus on-demand SeekableSource asset reads with no disk cache, keeping D183 — source: Q15, round 1
- D247 [DELEGATED] Q16 reading latency and capacity targets: option (a) at most 150 ms 5 MB EPUB open (PT-2), at most 300 ms 500 MB CBZ Tier 1 (PT-1), 120 s and 512 MB PSS per file on the 768 MiB AVD — source: Q16, round 1
- D248 [DELEGATED] Q17 reopen and recovery: option (a) detect source changes by full SHA-256 and remap locators atomically while preserving bookmarks and annotations, keeping D22/D37/D85 — source: Q17, round 1
- D249 [DELEGATED] Q18 infinite scroll mechanics: option (a) normalized section[data-spine=N] append with body-only merge, one shared bridge script and CSS, 300 px sentinel prefetch, serialized append queue, adapted from smoltome — source: Q18, round 1
- D250 [DELEGATED] Q19 internal EPUB links and footnotes: option (a) intercept virtual-host <a> links and route chapter links through chapter navigation and #fragment links through in-document scroll, never navigating away from the bridge — source: Q19, round 1
- D251 [DELEGATED] Q20 in-chapter search: option (a) literal regex-safe find with prev/next and highlight scoped to the active chapter, including CJK substring matching — source: Q20, round 1
- D252 [DELEGATED] Q21 bookmarks and annotations: option (a) extend existing library.db bookmarks table to per-chapter labeled anchors with chapter ordinal and fraction — source: Q21, round 1
- D253 [DELEGATED] Q22 typography controls for EPUB: option (a) adjustable serif font size and line height via CSS variables, honoring dark/light/sepia theme and accent chrome — source: Q22, round 1
- D254 [DELEGATED] Q23 chrome hiding: option (a) keep the existing 3 s Reader toolbar auto-hide with center-tap toggle, keeping D116/D151 — source: Q23, round 1
- D255 [DELEGATED] Q24 inline illustration zoom: option (a) reuse existing 4x pinch zoom and pan with 4096 px / 16 MP in-memory re-decode cap for EPUB inline images — source: Q24, round 1
- D256 [DELEGATED] Q25 PDF rendering path: option (a) keep app-owned Pdfium JNI shim over SeekableSource and fix session scoping, page rendering, and page-turn defects, keeping D53/D194/D220 — source: Q25, round 1
- D257 [DELEGATED] Q26 comic and image-folder page ordering: option (a) natural/numeric sort of entry and child filenames with ComicInfo.xml metadata where present, WebP and JPEG preserved, because 1.jpg through 34.jpg sorts wrong lexicographically — source: Q26, round 1
- D258 [DELEGATED] Q27 corpus gate strength: option (a) strengthen tool/corpus_gate.py and the device runner to assert real chapter text, visible images, correct cover, chapter advance, and position restore on all 39 files beyond non-blank screenshot variance — source: Q27, round 1
- D259 [DELEGATED] Q28 version and release ceremony: option (a) v1.2.0 brownfield-extension with amend-and-refreeze, 14-gate sweep, cold review, audit and design swarms, and public GitHub Release only after explicit Oracle authorization — source: Q28, round 1
- D260 [DELEGATED] Q29 smallest common ReadingModel unit: option (a) lazy ordered ReadingSpan records {index, title, kind: html|raster|text, bytes-or-asset-ref, locator} produced by each format adapter, because it keeps XHTML, PDF pages, comic pages, and text streams uniform without eager conversion — source: Q29, round 2
- D261 [DELEGATED] Q30 WebView virtual asset resolution: option (a) one VirtualAssetResolver keyed by (sessionId, chapterOrdinal, normalizedHref) reading directly from SeekableSource via a cached central-directory entry map, replacing the frozen chapter-0 base — source: Q30, round 2
- D262 [DELEGATED] Q31 in-memory LRU scope: option (a) one bounded LRU shared by all formats holding chapter HTML and at most one decoded page bitmap (4 spine documents or 4 MB HTML), keeping 512 MB PSS headroom — source: Q31, round 2
- D263 [DELEGATED] Q32 per-session native handle caching: option (a) cache one parsed ZipFile central directory, PdfiumSession, and Junrar Volume per active session and close them in ActiveSession.close(), fixing PDF open fallback, CBR heap caching, and repeated CBZ validation — source: Q32, round 2
- D264 [DELEGATED] Q33 XML sanitization order: option (a) UTF-8 decode up to 8 MB, strip XML PI and standalone DOCTYPE in a 64 KiB linear scan, map named entities, reject residual DOCTYPE or <!ENTITY, strict XML parse, then render sanitized XHTML — source: Q33, round 2
- D265 [DELEGATED] Q34 internal DTD subsets: option (a) reject the chapter with UNSAFE_ARCHIVE, keeping D211 unchanged — source: Q34, round 2
- D266 [DELEGATED] Q35 CSS and inline styles in EPUB: option (a) allow in-EPUB CSS, inline styles, and font-face references through the virtual asset resolver with blockNetworkLoads=true and external URLs stripped, because the corpus has 26 CSS files, 22 fonts, and 13 inline styles — source: Q35, round 2
- D267 [DELEGATED] Q36 external links: option (a) strip or disable external links while keeping internal chapter and fragment links, because there is no INTERNET — source: Q36, round 2
- D268 [DELEGATED] Q37 broken local hrefs: option (a) drop broken href/src attributes while preserving text and log a bounded error code — source: Q37, round 2
- D269 [DELEGATED] Q38 SVG cover pages: option (a) resolve xlink:href through the virtual asset resolver so SVG covers render natively — source: Q38, round 2
- D270 [DELEGATED] Q39 stored fine CFI format: option (a) epubcfi(/6/<2*ordinal>!/2[c<chapter>:f<5-digit-ticks>]) using the real spine step and explicitly handling linear=no itemrefs — source: Q39, round 2
- D271 [DELEGATED] Q40 exact position restore on reopen: option (a) pass the saved locator into getPage without overwriting library.db, then call epubJumpCfi after WebView onPageFinished targeting the correct data-spine section, fixing B5/B7 — source: Q40, round 2
- D272 [DELEGATED] Q41 GET_PAGE side-effect policy: option (a) never write progress as a side effect of prefetch, append, or TOC jump; only explicit updateProgress from scroll and navigation writes, fixing B5/M6 — source: Q41, round 2
- D273 [DELEGATED] Q42 active-section scroll fraction: option (a) (scrollY - sectionTop) / max(1, sectionHeight - viewportHeight) clamped 0..1 and emitted only from the active section, fixing M1 — source: Q42, round 2
- D274 [DELEGATED] Q43 sentinel and append state: option (a) IntersectionObserver with 300 px rootMargin, serialized append queue, and generation token to discard stale appends, adapted from smoltome — source: Q43, round 2
- D275 [DELEGATED] Q44 Tier-3 non-seekable PDF open: option (a) await stream EOF bounded by the cache cap before FPDF_LoadCustomDocument and propagate BridgeFailure with the bounded-cache message on failure, fixing C2 — source: Q44, round 2
- D276 [DELEGATED] Q45 Pdfium native memory at zoom: option (a) render RGBA directly into the caller's byte buffer with FPDF_REVERSE_BYTE_ORDER and destroy FPDFBitmap before transfer, fixing H3 — source: Q45, round 2
- D277 [DELEGATED] Q46 Pdfium concurrency: option (a) synchronize per-PdfiumSession render and page count operations and make shim failure capture call-scoped, fixing H4 — source: Q46, round 2
- D278 [DELEGATED] Q47 m_GetBlock short reads: option (a) require result == size, else record SourceException and return 0, fixing H5 — source: Q47, round 2
- D279 [DELEGATED] Q48 CBR/RAR archive access: option (a) custom Volume over SeekableSource with per-session cached headers and no whole-stream buffering, fixing C3 — source: Q48, round 2
- D280 [DELEGATED] Q49 entry larger than 64 MiB: option (a) throw explicit ENTRY_TOO_LARGE instead of silently truncating, and decode image-folder children via ImageDecoder.createSource(pfd) with subsampling, fixing C4 — source: Q49, round 2
- D281 [DELEGATED] Q50 CBZ/CBR entry caching: option (a) cache validated sorted entry list and handle per session and close on ActiveSession.close(), fixing M7 — source: Q50, round 2
- D282 [DELEGATED] Q51 Tier-3 magic sniff race: option (a) wait for the first chunk or EOF before sniffing, treat unsupported probe result as null before claim-based detection, and create no throwaway Tier-3 stream, fixing H1 — source: Q51, round 2
- D283 [DELEGATED] Q52 ChunkWriter stall clock: option (a) start the 10 s stall timer after the first successful read with a separate initial-connect timeout, fixing H6 — source: Q52, round 2
- D284 [DELEGATED] Q53 image-folder zoom and naming: option (a) call renderAtScale(index, scale) for folder zoom and use OpenableColumns.DISPLAY_NAME for sorting and TOC, fixing H2/M5 — source: Q53, round 2
- D285 [DELEGATED] Q54 full-file SHA-256 on page turns: option (a) run full hashing off the page-turn path and use a bounded head+tail+size/mtime check on page turn, fixing H7 while preserving D22/D37 detection — source: Q54, round 2
- D286 [DELEGATED] Q55 Reader chrome during the architecture fix: option (a) keep all four surfaces and existing gestures exactly as shipped, changing only content rendering and its error/locator surfaces — source: Q55, round 2
- D287 [DELEGATED] Q56 error card copy: option (a) bounded fixed error code plus generic 'This chapter could not be opened' with a Reload action and no paths or titles — source: Q56, round 2
- D288 [DELEGATED] Q57 concrete corpus gate assertions: option (a) assert chapter count, first and last chapter text non-empty, at least one image decoded, cover matches OPF, one chapter advance, and position-restore round-trip per file — source: Q57, round 2
- D289 [DELEGATED] Q58 regression baseline pin: option (a) pin v1.1.0 APK 93784cac..., its 8/8 ac-runner flows, 14-gate sweep, and 39-file corpus receipt to re-run before re-freeze — source: Q58, round 2
- D290 [DECIDED] When testing the reader, actually browse the books, manga, and light novels in the real corpus rather than relying only on synthetic fixtures or non-blank screenshot variance — browsing must include opening real covers, turning comic pages in natural order, and scrolling real LN chapters with visible text and illustrations — source: Oracle instruction, round 2
- D291 [DELEGATED] Q59 full SHA-256 change detection vs bounded page-turn check: option (a) continuous background full SHA-256 off the page-turn path with a bounded head+tail+size/mtime check on page turn and at most 200 ms wait for an in-flight background hash, because it preserves D22/D37 without adding seconds to page turns — source: Q59, round 3
- D292 [DELEGATED] Q60 new reader controls inside four-surface chrome: option (a) in-chapter search, per-chapter bookmarks, and serif size/line-height controls inside existing Reader sheets and toolbar only, with no fifth surface and no change to existing gestures, themes, or accent swatches, reconciling D250-D252 with D279 — source: Q60, round 3
- D293 [DELEGATED] Q61 Binder-safe large payload transport: option (a) deliver large chapter HTML or zoomed page images through the virtual asset resolver or an in-memory shared buffer with a small channel control message, never Base64 over MethodChannel, and propagate real errors to Dart, fixing C9 — source: Q61, round 3
- D294 [DELEGATED] Q62 live theme and font updates in EPUB WebView: option (a) add dedicated setReadingTheme and setTypography calls on locus/epubView/<id> that update CSS variables without reloading the chapter, fixing C17 — source: Q62, round 3
- D295 [DELEGATED] Q63 font size and line-height controls for EPUB: option (a) expose them in the existing Reader typography sheet for EPUB as well, overriding book CSS with !important on root typography — source: Q63, round 3
- D296 [DELEGATED] Q64 non-WebView EPUB fallback: option (a) render sanitized block text through native Flutter widgets with paragraph spacing and image placeholders, never raw XHTML markup — source: Q64, round 3
- D297 [DELEGATED] Q65 real browsing protocol: option (a) on the device driver open each file from the in-app SAF browser, view its real cover, scroll real LN chapters (first, middle, last) with visible text and illustrations, turn comic pages in natural numeric order (first, middle, last), verify PDF page turns and zoom, and confirm position restore after close and reopen — source: Q65, round 3
- D298 [DELEGATED] Q66 browsing depth versus all 39 files: option (a) run browsing assertions on all 39 files plus deep multi-chapter and multi-page passes on representative LN, manga, and PDF titles, because D290 asks for real browsing and D196/AC-382 require all 39 — source: Q66, round 3
- D299 [DELEGATED] Q67 browsing evidence format: option (a) numbered screenshots at cover, chapter page, illustration, mid-chapter scroll, page turn, and restored position plus a per-file JSON receipt with extracted-text length, decoded-image count, page/chapter index, PSS, and clean logcat — source: Q67, round 3
- D300 [DELEGATED] Q68 fix sequencing inside the amendment build: option (a) correctness first (XML/OPF/entity gates, spine index and CFI/progress, Binder transport, per-session native handles, then PDF/CBZ/CBR/Tier 3), then smoltome-style reading controls and polish, following TAM Sequencing Law — source: Q68, round 3
- D301 [DELEGATED] Q69 20 mechanical ACs with gate fields still declared manual: option (a) convert them to executed driver flows in this amendment once the strengthened corpus gate and browsing receipts exist, so their kind matches their green gate receipts — source: Q69, round 3
- D302 [DECIDED] Pre-freeze abstract shown in chat, Oracle confirmed and authorized cold review, REVIEW rev 32, and Stage 2 one-shot build with parallel subagents within reason. Cold review precedes freeze per Freeze Law — source: Oracle instruction, round 3
- D303 [DECIDED] Pin exact fine-CFI generator and decoder as epubcfi(/6/<2*(rawItemrefIndex+1)>[id]!/2[c<linearOrdinal>:f<ticks>]) with zero-padded five-digit ticks and a unit test for a linear=no itemref at index 0 — source: cold spec reviewer F-01, round 4
- D304 [DECIDED] Unify the XXE-safe XML pipeline across container.xml, OPF, NCX, nav XHTML, and spine XHTML: 8 MB decode cap, reject <!ENTITY and internal subsets, 64 KiB linear prolog scan stripping PI and standalone DOCTYPE including PUBLIC and SYSTEM with no fetch, empty EntityResolver, strict parse, superseding the OPF/NCX strictness split in §3.14.3 — source: cold spec reviewer F-02, round 4
- D305 [DECIDED] Pin the exact 252-name HTML4/XHTML named-entity table in tool/xhtml-entities.json and map it to numeric character references before the fail-closed re-scan — source: cold spec reviewer F-13, round 4
- D306 [DECIDED] Preserve the AUD-13 anti-fabrication rule: keep mechanical ACs with gate fields declared manual until Stage 7 executes real flows and produces green gate receipts, deferring D301's conversion until those receipts exist — source: cold spec reviewer F-04/F-05, round 4
- D307 [DECIDED] Adjudicate D255 against AC-231: whole-page EPUB pinch zoom stays disabled, and D255 is superseded by illustration-scoped 4x zoom and pan with the 4096 px / 16 MP cap and explicit gesture arbitration — source: cold spec reviewer F-08, round 4
- D308 [DECIDED] _loadPage uses a latest-wins pending chapter index and monotonic load epoch to cancel superseded loads and flush when loading clears — source: cold spec reviewer F-12, round 4
- D309 [DECIDED] Amend §5.1 and docs/V12-INTERFACES.md with v1.2 channel schemas: loadHtml(chapterOrdinal), Binder-safe control message plus virtual asset resolver or ashmem buffer, and view-scoped setReadingTheme and setTypography — source: cold spec reviewer F-09, round 4
- D310 [DECIDED] Cold review disposition round 2: amend D305 to the 252 HTML4/XHTML names plus XML apos (253 total) in tool/xhtml-entities.json; qualify D218 by D304 for unified OPF/NCX/XHTML standalone DOCTYPE stripping, D258 by D298/§3.15.29 for format-specific corpus predicates, and D270 by D303 for exact raw-itemref CFI steps. Supersedes those three delegated statements — source: cold spec reviewer N-02/N-04, round 5
- D311 [DECIDED] Amend D293 Binder-safety threshold: any Base64-inflated payload larger than 768 KiB raw must use the virtual asset resolver, ashmem PFD shared buffer, or native texture handle; 900 KiB applies only to non-Base64 control messages — source: cold spec reviewer N-05, round 5
- D312 [DECIDED] Cold spec review closed with VERDICT READY TO FREEZE after four disposition rounds recorded in spec/review-findings-v12.md; REVIEW revision 32 is FROZEN with D1–D312, 0 OPEN, 576 single-claim ACs, and Stage 2 parallel build authorized by the Oracle — source: cold spec reviewer final disposition, round 5
- D313 [DECIDED] Oracle authorized public GitHub release of v1.2.0 conditional on green 39-of-39 real browsing corpus gate, full 14-gate sweep, and signing gate, overriding the D46/D69 local-only hold for this release — source: Oracle conditional release instruction, round 5
- D314 [DECIDED] Oracle authorized replacing the lost v1.0 to v1.1 release signing identity after `/tmp/opencode/locus-release.jks` was removed with ephemeral temp storage: generate a new release keystore stored in a permanent backup outside the repository, sign v1.2.0 with v1+v2+v3 schemes, pin the new certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea` in §5.6 and AC-181 for v1.2.0 and later, retain `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d` as the historical v1.0.0 to v1.1.0 certificate, and document that v1.2.0 requires uninstalling v1.1.0 before installation — source: Oracle answer to signing-key loss query, round 6
- D315 [DECIDED] Oracle directed immediate public release of v1.2.0 for direct phone testing before the full 39-file corpus gate and 8 device flows were rerun to green, overriding the D313 green-gate precondition for v1.2.0 only while retaining the 14-gate sweep and signing gate as release preconditions and recording the incomplete emulator corpus rerun and phone acceptance as open loops — source: Oracle instruction to stop emulator tests and release for self-testing on phone
- D316 [DECIDED] Oracle chose All Files Access plus SAF fallback for the v1.3 in-app file manager: on Android 11+ with MANAGE_EXTERNAL_STORAGE granted, the Locations view lists Internal storage and mounted removable volumes browsed directly with "r"-only ParcelFileDescriptor reads through Tier 1 DirectSource, while existing pinned SAF tree grants remain as Added folders and Add folder via ACTION_OPEN_DOCUMENT_TREE; when All Files Access is off, SAF folder grants remain usable and Allow file access opens the system all-files-access screen; no INTERNET and no copies are preserved; supersedes: D175, D219 — source: Oracle answer to storage-access forced-choice question, v1.3 amendment round 1
- D317 [DECIDED] The picker becomes coherent around one Browse files entry (TalkBack Browse files and folders) that opens an in-place Platinum file manager inside the Picker/Recents body: Locations lists storage roots and Added folders with Add folder and Allow file access; folder view shows a tappable breadcrumb, folders-first case-insensitive natural sorting, dotfiles hidden, compact file-manager rows with format and human-readable size, disabled P0 formats dimmed with Settings -> Format handlers reason, and one Open as image folder action when a folder contains images; there are no rename, copy, move, delete, share, or create-folder actions; the Picker pinned-folder top row and the second Browse folders home button are removed; Settings area 1 retains SD card access / folder grants and Grant folder access and adds All files access status with Manage file access; SAF child enumeration lists children of the document id rather than the tree root; supersedes: D204 — source: Oracle instruction to make the picker coherent and build a simple Termux and Material Files style file manager inside Locus, v1.3 amendment round 1
- D318 [DECIDED] EPUB reader defect fixes for Tearmoon and other multi-spine books: native EpubPlatformView dispatches scroll, centerTap, spineEnd, pageFinished, chapterLink, and internalLink events to the Android main thread before MethodChannel invocation while asset and external-link failures remain local LogBuffer codes, sanitized document base href includes a trailing slash so relative head stylesheets resolve through VirtualAssetResolver, and theme/typography JS is null-root safe and reapplied on page finish — source: reproduced Tearmoon Empire scroll stall and stylesheet 404 on the API 36 emulator, v1.3 amendment round 1
- D319 [DECIDED] Pre-freeze abstract for the v1.3 amendment shown in chat and confirmed by the Oracle, authorizing the cold spec review and freeze — source: pre-freeze abstract, v1.3 amendment round 1
- D320 [DECIDED] v1.3 gate and test maintenance: update no_copy_gate.py and grants_gate.py predicates to permit internal read-only file: handles and ParcelFileDescriptor MODE_READ_ONLY while still forbidding write modes, write APIs, path display, path logging, and external handoff, and update Picker/Recents, Settings, and widget test expectations to the single Browse files entry and file manager UI; baseline gates and tests stay green in their updated v1.3 form — source: cold spec review F-06, v1.3 amendment round 1
- D321 [DECIDED] Cold spec review closed with NO BLOCKERS OR MAJORS after a cold pass and two verification loops recorded in spec/review-findings-v13.md; spec revision 35 is FROZEN with D1-D321, 0 OPEN, and 696 single-claim ACs, and the Stage 2 build of the v1.3 file manager and EPUB scroll fixes is authorized — source: cold spec reviewer closure, v1.3 amendment round 1
