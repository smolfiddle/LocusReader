# Locus Reader — Normative Specification

| Field | Value |
|---|---|
| Artifact | Locus Reader — a no-copy Android e-book, comic, and image-folder viewer |
| Date | 2026-12-26 |
| Status | FROZEN (revision 25) |
| Decisions | 216 (D1 to D216), 0 OPEN |
| Completeness at draft | 100% |
| Skill version | 0.10.0 |
| Author | jjjarder |

<!-- Status lifecycle: DRAFT → REVIEW → FROZEN. Set REVIEW at review start; the revision counter increments on each logged revision. -->

## 0. How to Read This Spec

Written for the AI Builder that will implement this artifact. The human reviewer reads to verify intent.

- Status FROZEN means this spec is the single source of truth. Implementation MUST conform or raise a spec query citing a decision number. (D14)
- Lines beginning `NOTE:` are Oracle review annotations. The Scribe enumerates every NOTE and revises; the human does not edit normative text directly. (D14)
- OPEN markers are unresolved. Do not implement affected areas while OPEN items exist unless the Oracle records a waiver. (D14)
- MUST, SHOULD, MAY follow RFC 2119. (D14)
- The non-normative pre-freeze abstract was shown to and confirmed by the Oracle before cold review; the contract governs. (D72)
- The Oracle extended the cold review loop beyond three rounds to close remaining blockers and majors. (D81)
- Freeze Gate passed with a clean cold review, 0 OPEN decisions, and both structural verifiers green. (D94)
- Stage 7 emulator flow execution was initially waived for host memory (D98) and subsequently executed on a 768 MiB AVD with 8/8 mapped flows and TXT/CBZ/EPUB/PDF renderer checks PASS (D99); human device acceptance remains a Stage 9 gate. (D98) (D99)

## 1. Goals and Non-Goals

### 1.1 Goals
- G-1. Open a book, comic, or image folder from any Android document provider and render it without writing any persistent copy of its bytes. (D2) (D23) (D55)
- G-2. Preserve the source file byte-identically by opening it read-only with no write code path anywhere in the app. (D32)
- G-3. Separate permanent metadata (`library.db`) from disposable book bytes (`session.db`) so a leaked or backed-up database never contains book content. (D3)
- G-4. Select automatically among three byte-source tiers (direct seekable fd, persistent folder grant, temporary SQLite chunk buffer) behind one tier-agnostic `SeekableSource` interface. (D4) (D5) (D61) (D73)
- G-5. Render page 1 progressively for non-seekable sources by streaming 4 MB chunks into `session.db` while the parser blocks only on chunks it needs. (D6) (D12) (D56) (D78)
- G-6. Preserve progress, bookmarks, highlights, and notes keyed by full-content SHA-256 so moving or renaming a file does not lose reading position. (D7) (D21) (D67) (D75)
- G-7. Support P0 formats EPUB, PDF, CBZ, CBR, TXT/HTML/Markdown and loose image folders. (D17) (D45)
- G-8. Present exactly four UI surfaces: Picker/Recents, Reader, Settings, and a one-time First-run banner. (D8) (D41)
- G-9. Keep the app fully offline with no `INTERNET` permission and no stored secrets. (D27) (D31)
- G-10. Maintain a 1:1 coherent mapping between feature docs and feature code modules, with one canonical index. (D59) (D48)

### 1.2 Non-Goals
- NG-1. No "Import" button, import folder, or automatic folder scanning. (D1) (D10)
- NG-2. No library folder that accumulates book files. (D10)
- NG-3. No cover grid on launch or multiple launcher icons. (D10) (D41)
- NG-4. No cloud sync of book content. (D10)
- NG-5. No DRM decryption. (D10)
- NG-6. No path-to-URI resolution trick, `file://` URI handoff, or third-party reader proxy. (D2)
- NG-7. No P1/P2 formats (MOBI, AZW3, FB2, DJVU, DOCX, ODT, RTF) in v1. (D17)
- NG-8. No network permission, telemetry, HTTP range fetching, or crash-reporting SDK. (D27) (D44) (D78)
- NG-9. No MuPDF or other AGPL-3.0 component in the app; the concept's MuPDF choice (D19) is superseded by Apache-2.0-compatible Pdfium. (D19) (D53) (D47)

## 2. Data Model

### 2.1 Byte-source contract
- `SeekableSource` exposes `read(offset: Long, length: Int): ByteArray` and `size(): Long`; every format parser depends only on this interface. (D5)
- `DirectSource` wraps a seekable `ParcelFileDescriptor` without a tree grant. (D4) (D5) (D73)
- `PersistentSource` resolves a single child document under a granted tree and delegates to a read-only seekable child descriptor; tree-grant enumeration for image folders is a separate service, not a `SeekableSource`. (D61) (D73)
- `ChunkResolver` wraps `session.db` and blocks until the requested 4 MB chunk exists. (D4) (D5) (D6)
- Tier precedence is seekable descriptor without tree grant (Tier 1), seekable child under persistent tree grant (Tier 2), non-seekable stream (Tier 3). (D73)

### 2.2 Permanent metadata database (`library.db`)
- `library.db` lives in the app internal data directory, is permanent, and contains no book bytes. (D3) (D7)
- Table `books` (v1.0 `folder_grant` column is migrated into the v1.1 pinned-grants table by D178/D175): `session_uuid TEXT PRIMARY KEY`, `id TEXT` (nullable full-content SHA-256 until backfill), `last_uri TEXT`, `folder_grant TEXT`, `authority TEXT`, `display_name TEXT`, `provider_root TEXT` (nullable when the provider exposes no tree root), `format TEXT`, `title TEXT`, `size INTEGER`, `mtime INTEGER`, `progress REAL` (0.0–1.0), `locator TEXT`, `last_opened INTEGER`. (D7) (D67) (D90)
- Table `bookmarks`: `book_id TEXT`, `locator TEXT`, `note TEXT`, `created_at INTEGER`; `book_id` holds `session_uuid` until hash backfill, then `id`. (D7) (D26) (D67) (D75)
- Table `annotations`: `book_id TEXT`, `locator TEXT`, `highlight TEXT`, `note TEXT`, `created_at INTEGER`; `book_id` follows the same re-key rule as bookmarks. (D7) (D26) (D67) (D75)
- Schema changes use versioned SQLite migrations with a tested upgrade path; drop-and-recreate is forbidden. (D22)
- `library.db` is excluded from Android Auto Backup. (D28)
- Metadata JSON export and Clear recent books are available inside the "clear recent books" Settings area. (D29) (D70)

### 2.3 Disposable session database (`session.db`)
- `session.db` lives in `cacheDir`, holds the currently open book only, and is deleted on close. (D3) (D11)
- Table `chunks`: `chunk_index INTEGER PRIMARY KEY`, `data BLOB NOT NULL`; chunk size is 4 MB. (D6)
- Pragmas are `journal_mode = OFF`, `synchronous = OFF`, `temp_store = MEMORY`. (D6)
- The default session cache cap is 256 MB and is configurable in Settings; at the cap, storage stops but reading and hashing continue to EOF. (D9) (D35) (D57)

### 2.4 Identity and locators
- Primary book identity is SHA-256 of full byte content; a Tier 3 open creates a session UUID first and backfills `id` after EOF, merging duplicate content-hash rows transactionally. (D21) (D13) (D57) (D67) (D75)
- An incomplete Tier 3 row with NULL `id` is matched on re-pick by `authority + display_name`, corroborated by `size`/`mtime` when available and confirmed by the user; after hashing, backfill transactionally absorbs the incomplete row into any complete row sharing the new SHA-256. (D90) (D88)
- EPUB locators are CFIs. (D20)
- PDF, CBZ, CBR and image-folder locators are page indices; TXT, HTML and Markdown locators are character offsets. (D71)

### 2.5 Format claim map
- Static manifest `VIEW` filters claim EPUB (`application/epub+zip`, `.epub`), PDF (`application/pdf`, `.pdf`), CBZ (`application/vnd.comicbook+zip`, `.cbz`), CBR (`application/vnd.comicbook-rar`, `.cbr`), and TXT/HTML/Markdown (`text/plain`, `text/html`, `text/markdown`, `.txt`, `.html`, `.htm`, `.md`); image folders enter through a granted tree URI. (D17) (D45) (D58)
- Settings toggles gate in-app handling of each claimed MIME type and extension; they do not alter OS Sharesheet visibility. (D51) (D58)

## 3. Normative Behavior

### 3.1 Entry and intent handling
- 3.1.1. A `VIEW` intent carrying a `content://` URI for an enabled format opens directly into the Reader surface. (D8) (D58)
- 3.1.2. Launcher entry shows the Picker/Recents surface. The v1.0 "Pick a file" `ACTION_OPEN_DOCUMENT` entry is retired by D175; v1.1 primary entry is the in-app SAF browser in §3.13.3. (D8) (D36) (D175)
- 3.1.3. Launching with no `VIEW` intent and no recent books shows the Picker/Recents empty state with "Browse files" and "Browse folders" actions, superseding the v1.0 "Pick a file" and file-manager hint in D36. (D36) (D175)
- 3.1.4. The v1.0 single `folder_grant` column and "Open image folder" control are superseded by D175/D178; v1.1 acquires an initial tree grant via `ACTION_OPEN_DOCUMENT_TREE`, migrates it into the pinned-grants table, and routes folder entry through the in-app SAF browser. (D64) (D38) (D45) (D175) (D178)

### 3.2 Source opening and tier selection
- 3.2.1. Every source is opened with `ContentResolver.openFileDescriptor(uri, "r")`; no code path passes `"w"`, `"rw"`, `"wt"`, or `"rwd"`. (D32) (D2)
- 3.2.2. Seekability is probed with `Os.lseek(fd, 0, SEEK_CUR)`. (D4)
- 3.2.3. A seekable descriptor without a tree grant uses Tier 1 `DirectSource`; a seekable child under a persistent tree grant uses Tier 2 `PersistentSource`; a non-seekable stream uses Tier 3 `ChunkResolver` over `session.db`. (D4) (D5) (D61) (D73)
- 3.2.4. Tier selection happens once at open, is fixed for the session, and is invisible to format parsers. (D5) (D73)

### 3.3 Progressive buffering and cleanup
- 3.3.1. `ChunkWriter` streams a non-seekable source into `session.db` in 4 MB rows on a bounded background worker. (D6) (D33)
- 3.3.2. `ChunkResolver` returns immediately for available chunks and blocks only on missing chunks within the retained cap; a wait for a chunk beyond the cap aborts after 5 s, and a stalled or failed in-cap writer aborts after 10 s with a local "stream interrupted" error. (D6) (D77) (D82)
- 3.3.3. When storage would exceed the configured cache cap, chunk writes stop, a bounded-cache notice is displayed, already-readable pages stay available if a page is displayed, and the writer continues reading to EOF solely to complete SHA-256 hashing. (D35) (D57) (D84)
- 3.3.4. `session.db` is removed by three independent triggers: explicit delete on book close, a stale `session_*.db` sweep on app start, and `onTrimMemory` restricted to closed or stale sessions. (D11) (D66)
- 3.3.5. The current page stays readable while a far-page jump waits for the background buffer. (D12) (D35)

### 3.4 Identity and metadata persistence
- 3.4.1. Every open records `authority`, `display_name`, and nullable `provider_root` plus `size`/`mtime` when the provider exposes them; on a seekable open, SHA-256 is computed and `library.db` is upserted in the background only after validation passes; on a Tier 3 open, `id` is backfilled after EOF and duplicate content-hash rows (including NULL-`id` incomplete rows) are merged in one transaction that re-keys `bookmarks` and `annotations` and unions their entries. (D21) (D13) (D65) (D67) (D75) (D88) (D90)
- 3.4.2. Every page turn updates progress and locator in `library.db` inside an all-or-nothing transaction, except a Tier 3 reopen before content-hash resolution where writes are deferred so saved progress is not overwritten (D190). (D7) (D22) (D190)
- 3.4.3. A Recently read entry with NULL `id` offers "Re-pick file"/resume regardless of `last_uri` grantability; an entry whose `last_uri` is not grantable keeps its metadata and offers "Re-pick file" that hashes the re-picked file, matches complete rows by `id` and incomplete rows by `authority + display_name` with opportunistic `size`/`mtime` corroboration and user confirmation (superseding the unusable `last_uri + size + mtime` key in D74 and the tree-only `provider_root` key in D83), and starts a fresh row without touching the old row when no confident match exists. (D34) (D21) (D74) (D83) (D88) (D90)
- 3.4.4. External modification of an open seekable source is detected via asynchronous, throttled full hashing (at most once per 5 s) at open and page-turn checkpoints and offers a reload that validates the new bytes before writing, atomically migrates `id`, `bookmarks`, and `annotations` to the new SHA-256 (merging via D75 when it exists), and retains or clamps locators locally; Tier 3 streams are immutable once consumed and edits are detected on reopen. (D37) (D68) (D79) (D65) (D85)
- 3.4.5. Recently read rows display title, format, progress, and a small left in-memory cover thumbnail (D180/D201 supersedes "only"); file paths are hidden by default. (D30) (D180) (D201)
- 3.4.6. The one-time First-run banner is dismissed permanently after the first successful open. (D8)

### 3.5 Format rendering
- 3.5.1. EPUB renders reflowable XHTML/CSS in an Android WebView fed by a virtual asset loader over `SeekableSource`, with no extracted on-disk copy. (D18)
- 3.5.2. PDF renders through an app-owned JNI shim loading `libmodpdfium.so` (fallback `libpdfium.so`) from `io.github.oothp:pdfium-android:1.9.5-beta01` and calling `FPDF_LoadCustomDocument` with `m_GetBlock` backed by `SeekableSource.read` on a background worker; the AAR's `PdfiumCore` (hard-coded to `pread`) is not used. (D53) (D80) (D87) (D96)
- 3.5.3. CBZ reads use `org.apache.commons:commons-compress:1.28.0` `ZipFile` over a `SeekableByteChannel` adapter backed by `SeekableSource`; zip4j is not used. (D63) (D80)
- 3.5.4. CBR (RAR4 and RAR5) is read through Junrar, and its UnRAR license notice is shipped in the app. (D39) (D47) (D62)
- 3.5.5. TXT, HTML and Markdown are parsed as progressive text streams. (D12) (D17)
- 3.5.6. An image folder is opened from a granted tree URI, its image children are enumerated in filename order through `DocumentsContract`, and each image is decoded in place with no copy. (D45) (D64) (D61)
- 3.5.7. Tier 3 is sequential-only: head-first formats (TXT/HTML/Markdown, linearized PDF) render progressively, while ZIP and non-linearized PDF require a full buffer bounded by the 256 MB cap; no ranged or HTTP-range tier exists. (D12) (D56) (D78)

### 3.6 Security and input validation
- 3.6.1. Archive entry counts, uncompressed sizes, and entry paths are validated against traversal and decompression bombs before rendering, and parsing runs in a bounded worker. (D33)
- 3.6.2. The manifest declares no `INTERNET` permission. (D27)
- 3.6.3. The app stores no secrets, keys, or tokens. (D31)
- 3.6.4. Third-party license notices are embedded as `assets/THIRD_PARTY_NOTICES.md` and mirrored in `docs/THIRD_PARTY_NOTICES.md`. (D62) (D47)

### 3.7 Reader surface
- 3.7.1. Tap center toggles the toolbar (progress, table of contents, bookmark, settings); at 1x zoom, tapping left/right edges or horizontal swiping turns pages, and above 1x zoom those gestures pan the page (D187). (D24) (D41) (D187)
- 3.7.2. Back closes the book and deletes `session.db`. (D11) (D8)
- 3.7.3. Reading theme offers dark (default), light, and sepia; dark replaces system-follow as the launch default (D100 supersedes the default in D25). (D25) (D100) (D101)
- 3.7.4. Bookmarks, highlights, and notes are created and persisted per book and locator. (D26) (D7)
- 3.7.5. Table of contents and reader display settings appear as sheets, not additional surfaces. (D41)
- 3.7.6. All interactive controls carry TalkBack labels, ≥48dp touch targets, and support dynamic type. (D42)

### 3.8 Settings surface
- 3.8.1. Settings contains exactly six areas: SD card access / folder grants, format handlers, reading theme, session cache cap (default 256 MB), clear recent books (including metadata JSON export), and about / privacy statement (including the local diagnostic log viewer). (D9) (D70) (D35) (D29) (D44)
- 3.8.2. Settings has no "import folder" control. (D9) (D10)

### 3.9 Failure behavior and diagnostics
- 3.9.1. Error conditions follow the matrix in §4 and never delete metadata implicitly. (D22) (D34)
- 3.9.2. Failures leave entries in a local-only diagnostic log viewable in Settings; no diagnostics leave the device. (D44) (D27)

### 3.10 Documentation and code coherence
- 3.10.1. Feature documentation (`docs/features/<feature>/`) mirrors feature code (`lib/features/<feature>/`) 1:1; canonical root prose (`README.md`, `ARCHITECTURE.md`, `FORMATS.md`, `PRIVACY.md`, `THIRD_PARTY_NOTICES.md`, `docs/adr/`) is exempt and `README.md` is the single index. (D59) (D48)
- 3.10.2. Every testable normative behavior rule in §3 maps to a named module and at least one single-claim acceptance criterion in §7. (D59) (D50) (D76) (D91) (D92) (D93)
- 3.10.3. Architectural decisions are recorded as ADRs that cite decision numbers from `spec/decisions.md`. (D48) (D14)

### 3.11 Build, test, and release gates
- 3.11.1. Test books are deterministic generated fixtures with golden SHA-256 checksums, produced by test code and never committed as binaries. (D52)
- 3.11.2. `tool/sweep.sh` runs analyze, tests, and secret checks locally; `.github/workflows/ci.yml` runs the same gates on push/PR and never publishes automatically. Pushing to the VCS remote is a Stage 9 human gate. (D49) (D69) (D46)
- 3.11.3. Acceptance evidence consists of ac-runner AC coverage/execution, uitap flows, numbered screenshots, and golden fixtures. (D50)

### 3.12 Visual Refresh Amendment (Platinum-first nostalgic minimalism, D100–D153)

- 3.12.1. Scope is visual tokens, component restyling, dark-default theme behavior, a user-configurable accent setting, and ~3 s Reader toolbar auto-hide; no other flow, surface, or feature is added. (D128) (D142) (D151)
- 3.12.2. Launch default is dark mode; light and sepia remain selectable via Reader toolbar and Settings → Reading theme; system-follow is retired. (D100) (D101) (D102) (D146)
- 3.12.3. Dark chrome uses midnight navy #0B1622 with a flat bevel-framed backdrop and 2px raised outer chrome bevels; the dark reading page uses warm charcoal #161514 separated by a #6E8291 border (4.57:1 against both). (D104) (D106) (D109) (D132) (D143) (D149)
- 3.12.4. Structural language is Platinum-first: 2px raised chrome, pinstripes, restrained glass, and soft bokeh confined to the empty state; D131's lavender example is superseded by configurable AA-safe accent swatches defaulting to ice silver #B9C9D6 in dark. (D103) (D105) (D110) (D127) (D129) (D130) (D131) (D141) (D144)
- 3.12.5. Bevel hierarchy is 2px outer chrome frames, 1px inner backdrop frame, and 1px bevel buttons and matte panels; frosted glass with a 1px bevel appears on notices and the first-run banner only. (D106) (D107) (D108) (D109) (D114) (D152)
- 3.12.6. Settings uses grouped beveled panels with pinstriped section headers and classic beveled checkboxes/radios; accent swatches live inside the existing "reading theme" area, keeping Settings at exactly six areas. (D9) (D119) (D120) (D133) (D134) (D145)
- 3.12.7. Headers use a navy gradient with left-aligned title in dark and light, and a bronze-bevel parchment header in sepia; the Reader toolbar is pinstriped and auto-hides after ~3 s with tap-center toggle. (D113) (D116) (D117) (D150)
- 3.12.8. Recently read rows are inset wells with 1px bevel separators and a small format badge while displaying metadata, a small left in-memory cover thumbnail, and progress, and never displaying file paths; progress shows a bar plus percentage in a framed badge, extended to an interactive scrubber by D185. (D30) (D115) (D118) (D180) (D185) (D201)
- 3.12.9. Typography uses serif headings with humanist sans controls; reading content remains an adjustable serif face. Icons are custom 2-tone glossy skeuomorphic with a 1px outline. (D111) (D112) (D125) (D139)
- 3.12.10. Light mode uses chrome #E6E9ED, page #F5F7FA, and header gradient #0A246A→#1F5E9C; sepia uses chrome #E8D9BE, page #F3E7D1, and header #D9C3A0 with 1px #8A5A2B bronze bevels. (D123) (D124) (D137) (D138) (D155)
- 3.12.11. One global accent swatch preference persists across all three themes; four AA-safe swatches define surface-role shades (D159 supersedes D148/D155 hexes and thresholds): Ice (dark #B9C9D6, light/sepia body #2E4D63, light header #D9E7F2, sepia header #1F3A4D); Slate Blue (dark #8FC2E8, body #1F4E75, light header #C7E2F7, sepia header #1A3E5E); Muted Lavender (dark #BDB4E8, body #544785, light header #E0D9F7, sepia header #3D3363); Warm Bronze (dark #E0B58A, body #6B421C, light header #F3DEC2, sepia header #5A3616). Every shade is ≥4.5:1 on its intended surfaces. (D147) (D148) (D155) (D159)
- 3.12.12. Motion is 120–180 ms quiet fades with pressed-bevel inversion and no spring; tap sounds are disabled. (D121) (D122) (D135) (D136)
- 3.12.13. All themes and accent swatches meet WCAG AA ≥4.5:1 text and ≥3:1 non-text contrast; ornament stays confined to chrome. (D126) (D127) (D140) (D141)
- 3.12.14. All amendment acceptance criteria are single-claim per D91, every testable §3.12 rule has at least one AC per D50/D153/D158, and the AC-72/AC-173 retirement notes in D154/D156 are superseded by active single-claim ACs in D158. (D50) (D91) (D153) (D154) (D156) (D158)

### 3.13 v1.1 Extension (real-world corpus and UX, D171-D216)

- 3.13.1. Baseline is FROZEN revision 23 (D1-D170, 181 ACs); the absolute no-copy invariant, `"r"`-only PFD, `SeekableSource`-only parsers, metadata-only `library.db`, and no `INTERNET` permission remain in force, and v1.1.0 is a brownfield-extension whose derived book bytes live only in memory or `session.db`. Cold and security review pass-1 findings were adjudicated before the planned freeze. (D171) (D172) (D176) (D209) (D210) (D212) (D213) (D214) (D215) (D216)
- 3.13.2. The local corpus gate is parameterized by `LOCUS_CORPUS_ROOT` (local default `/home/jjjarder/Desktop/LN-MANGA_ETC`, 39 files, 557.6 MiB, 19 EPUB, 15 PDF, 4 CBZ, 1 AZW3), with a locally generated hash manifest and per-file PASS conditions: open via SAF, render first page or chapter, turn at least one page without fatal error or OOM, and expect UNSUPPORTED_FORMAT for AZW3; deterministic generated fixtures remain the only committed binaries. (D173) (D196)
- 3.13.3. One in-app SAF file browser is the sole internal entry point for both single books and image folders, superseding `ACTION_OPEN_DOCUMENT` in §3.1.2 (D8/D36) and the v1.0 "Open image folder" control in §3.1.4 (D64); it acquires its initial root via `ACTION_OPEN_DOCUMENT_TREE` or a pinned grant, enumerates only `DocumentsContract` children, never resolves file paths or copies bytes, uses Platinum inset wells with 1px bevels and a pinstripe header, lists supported items with dimmed disabled P0 formats and a reason naming the Settings format-handler toggle, and keeps the existing four surfaces and sheets. (D174) (D175) (D198) (D203) (D205)
- 3.13.4. Multiple pinned SAF tree grants are stored in a new metadata-only table excluded from Auto Backup, migrated versionedly from the single `folder_grant` column in §2.2 (D7) via D22, and appear as a compact top row on Picker/Recents while Settings stays at six areas; only `FLAG_GRANT_READ_URI_PERMISSION` is taken and persisted after `takePersistableUriPermission` succeeds, incoming directory `VIEW` URIs must be `content://` with verified read permission before enumeration or pinning, and revoked pins are pruned. (D178) (D179) (D204)
- 3.13.5. A narrow `VIEW` intent-filter claims `vnd.android.document/directory` and tree URIs so external file managers such as Material Files offer Locus in Open With for folders, without broad document or wildcard MIME claims. (D179) (D206)
- 3.13.6. Recently read rows show a small left cover thumbnail decoded on demand from the book's cover in memory, with AC-150 retired as redundant by D180/D201 and the no-cover-thumbnail rule in DC-2 superseded while retaining "never file paths" via AC-66; cover bytes are never written outside `session.db` or to any `library.db` column, are read through an `"r"`-only PFD over `SeekableSource` with no image cache, use bounded `ImageDecoder` with a longest-side ceiling of 2048 px and a 250 ms timeout, and skip on failure. (D176) (D180) (D193) (D201) (D207)
- 3.13.7. A Recently read row whose stored URI is not grantable shows no cover and offers Re-pick file to re-link by content hash. (D181)
- 3.13.8. EPUB reading uses continuous vertical scroll across spine items with a fine-grained CFI locator, refining locator granularity in §2.4 (D20/D71) and replacing horizontal-swipe page turns for EPUB in §3.7.1 (D24). (D182)
- 3.13.9. Continuous EPUB scroll loads spine items sequentially through the virtual asset loader over `SeekableSource`, implementing §3.5.1 (D18) with an in-memory spine LRU of at most 4 spine documents or 4 MB of HTML and assets and no merged or extracted HTML on disk; the EPUB platform view keeps `LOAD_NO_CACHE`, `allowFileAccess=false`, `allowContentAccess=false`, and `blockNetworkLoads=true`. (D176) (D183)
- 3.13.10. A center tap on the EPUB `WebView` is forwarded by the native platform view to the existing Reader toolbar toggle, satisfying §3.7.1 (D24) and AC-67/AC-147 on the native view. (D184)
- 3.13.11. The framed Reader progress badge becomes an interactive scrubber located inside that badge, extending the display-only widget in §3.12.8 (D118) and mapping drag positions to chapters or page indices. (D185) (D189) (D202)
- 3.13.12. Pinch zoom applies to CBZ, PDF, and image folders only, with a maximum factor of 4x and bounded on-demand higher-resolution decode or PDF re-render capped at 4096 px per dimension and 16 MP per image in memory, with no on-disk tile cache. (D176) (D186) (D188) (D208)
- 3.13.13. Above 1x zoom, edge taps and horizontal swipes pan the page rather than turning pages, and both double-tap and an explicit button reset zoom to 1x. (D187)
- 3.13.14. EPUB progress is the chapter ordinal plus intra-chapter scroll fraction on a continuous 0.0 to 1.0 scale. (D189)
- 3.13.15. On a Tier 3 reopen, `library.db` progress writes are deferred until the content hash resolves so saved progress is preserved, qualifying §3.4.2/AC-120 and §4; a bounded buffer cap overflow shows an actionable notice. (D190) (D200)
- 3.13.16. Reopen format resolution falls back to stored `books.format` and read-only magic sniffing over `SeekableSource`, and classifies a missing URI grant as `GRANT_MISSING` before `UNSUPPORTED_FORMAT`, amending §2.5 (D17/D58), §3.4.3 (D34/D90), and §4 without bypassing disabled-format toggles or DRM refusal. (D191)
- 3.13.17. EPUB XML parsing amends the v1.0.1 content-level DOCTYPE and ENTITY rejection in `EpubRenderer.parseXml` by rejecting before parsing any `<!ENTITY` or DOCTYPE with an internal subset, defining a standalone DOCTYPE prolog as any DOCTYPE without an internal subset including `PUBLIC`/`SYSTEM` external identifiers, removing it whole by one linear-time pass scanning at most 64 KiB per document and discarding the external identifier without fetch or resolution, re-scanning the stripped buffer and failing closed on any residual DOCTYPE, ENTITY, or undefined entity reference, and keeping entity expansion disabled, an empty `EntityResolver`, and an 8 MB decode byte cap per document. (D192) (D211)
- 3.13.18. WebP entries in CBZ, image folders, and cover decode use bounded `ImageDecoder` with `setOnHeaderDecodedListener` and `setTargetSize` at a longest-side ceiling of 2048 px, implementing §3.5.3 (D63) image handling without disk copies. (D193)
- 3.13.19. A PDF reader session keeps one read-only Pdfium document open for the session and closes it on session end, implementing §3.5.2 (D87) over a session-scoped handle. (D194)
- 3.13.20. During page turns, the loading indicator overlays a fixed-size page viewport so the rendered image never resizes or recenters. (D195)
- 3.13.21. AZW3 is out of scope for v1.1.0 and reports unsupported format without attempting decryption. (D197)
- 3.13.22. Zoom and scrubber controls expose TalkBack zoom in, zoom out, reset, and slider actions with ≥48dp touch targets under §3.7.6 (D42). (D199)
- 3.13.23. Before v1.1.0 release eligibility, cold review, correctness and security audit swarms, and the full local corpus gate have green receipts; v1.0.1's D46/D69 override does not extend to v1.1.0. (D172) (D177)

## 4. Error-Handling Matrix

| Condition | Required behavior | Decision |
|---|---|---|
| Non-seekable `content://` stream | Create `session.db`, start `ChunkWriter`, hand `ChunkResolver` to parser; render page 1 once required chunks exist | (D4) (D6) (D12) |
| `session.db` reaches cache cap | Stop chunk writes, display bounded-cache notice, keep readable pages, continue hashing to EOF | (D35) (D57) |
| `ChunkResolver` waits > 5 s for a chunk beyond cap | Abort the wait, display "page beyond cache cap", keep current page readable only if a page is displayed | (D77) (D84) |
| In-cap `ChunkWriter` stalls or fails for > 10 s | Abort with "stream interrupted"; keep current page readable only if a page is displayed | (D82) (D84) |
| Sequential Tier 3 ZIP or non-linearized PDF needs bytes past cap | Show bounded-cache notice and render no pages; retain metadata | (D56) (D35) |
| Process crash or kill during Tier 3 | Sweep stale `session_*.db` from `cacheDir` on next app start | (D11) (D66) |
| System trims memory with an active reader | Leave the active `session.db` intact; trim only closed or stale sessions | (D66) |
| Incomplete row (NULL `id`), URI grantable or not | Offer "Re-pick file"/resume; re-opening a matching source attaches the existing `session_uuid` and backfill absorbs it into any complete SHA-256 row | (D88) (D75) |
| Recently read `last_uri` not grantable | Keep metadata, show "Re-pick file" to match by `id` or confirmed `authority + display_name` with size/mtime corroboration, else start a fresh row | (D34) (D90) |
| Tier 3 source deleted while open | Keep buffered pages readable under a "source unavailable" banner | (D60) (D40) |
| Tier 1/2 source deleted while open | Show unrecoverable-source error on next read; retain metadata and progress | (D60) |
| Seekable source edited externally | Detect via throttled async hash at open/page-turn, validate new bytes, atomically migrate id/annotations/locators on reload | (D79) (D85) (D65) |
| Archive entry traversal or size bomb | Reject the whole archive in bounded worker, write no `library.db` row | (D33) (D65) (D22) |
| Unsupported, disabled, or DRM-protected file | Show unsupported-format error; do not attempt decryption | (D17) (D10) (D58) |
| Launcher entry with empty recents | Show empty state with "Browse files" and "Browse folders" actions | (D36) (D175) |
| Recently read reopen with expired URI grant | Show GRANT_MISSING and offer Re-pick file by content hash | (D34) (D90) (D191) |
| Tier 3 reopen before content-hash resolution | Defer progress and locator writes so saved progress is preserved | (D7) (D22) (D190) |
| Metadata database write fails | Roll back transaction atomically and log locally | (D22) (D44) |
| Tier 3 far-page jump before chunk arrives | Keep current page rendered with loading indicator until chunk is written | (D12) (D35) |

## 5. Architecture

- 5.1. The app is a Flutter 3.41 Android application with a single `MethodChannel("locus/bridge")` to Kotlin for `ContentResolver`, `ParcelFileDescriptor`, SAF trees, `Os.lseek`, and native rendering bridges. (D15) (D32) (D5) (D95)
- 5.2. Minimum Android API is 30 (Android 11). (D16)

```
VIEW directory intent / in-app SAF browser / ACTION_OPEN_DOCUMENT_TREE / launcher
        │
        ▼
┌───────────────────────────────────────────────────────────────┐
│ Flutter UI (lib/)                                             │
│   features: picker_recent │ reader │ settings │ first_run    │
│   core:     errors │ logging │ theme                          │
└───────────────────────────┬───────────────────────────────────┘
                            │ MethodChannel("locus/bridge")
┌───────────────────────────▼───────────────────────────────────┐
│ Kotlin platform layer (android/app/src/main/kotlin/)          │
│   source/  DirectSource │ PersistentSource │ ChunkResolver    │
│   session/ ChunkWriter │ SessionDb │ CleanupSweep             │
│   render/  EpubRenderer │ PdfiumBridge │ ArchiveRenderer        │
│   meta/    LibraryDb (SQLite + migrations)                    │
└───────────┬───────────────────────────────┬───────────────────┘
            │ SeekableSource (read/size)    │ DocumentsContract
            ▼                               ▼
  read-only PFD / tree child      granted tree enumeration
  (Tier 1 / Tier 2)               (image folders, no copy)
            │
            ▼
     session.db cache (Tier 3, deleted on close)
```

- 5.3. `lib/core/` holds errors, local logging, and theme; `lib/features/` holds one directory per feature (`picker_recent`, `reader`, `settings`, `first_run`), mirrored 1:1 by `docs/features/`; renderer modules are `EpubRenderer`, `PdfiumBridge`, and `ArchiveRenderer`. (D59) (D48) (D15) (D97)
- 5.4. Root `README.md` is the single documentation index; `docs/ARCHITECTURE.md`, `docs/FORMATS.md`, `docs/PRIVACY.md`, `docs/THIRD_PARTY_NOTICES.md`, and `docs/adr/` hold canonical cross-cutting prose. (D59) (D48) (D95)
- 5.5. `tool/sweep.sh` and `.github/workflows/ci.yml` run analyze, test, and secret checks on every push/PR; neither publishes automatically. (D49) (D69)
- 5.6. Release artifacts are locally signed APKs plus SHA-256 checksums; the release APK carries v1 JAR signing entries (`META-INF/*.RSA` and `META-INF/*.SF`) plus v2 and v3 APK Signature Scheme blocks, verified by `tool/verify-release-signing.sh` using `apksigner` with `--min-sdk-version 23` and enforcing AC-177..AC-181; Stage 9 alone performs any public release, with the v1.0.1 patch explicitly authorized by D166 overriding D46/D69 for that release. (D46) (D49) (D165) (D166) (D167) (D168) (D169) (D170) (D177)
- 5.7. Native dependencies are pinned to `io.github.oothp:pdfium-android:1.9.5-beta01` (for `libmodpdfium.so` only, bypassing `PdfiumCore`) and `org.apache.commons:commons-compress:1.28.0`, with Junrar for RAR4/RAR5. (D80) (D87) (D39) (D96)

## 6. Locked Decisions Log

Round 0 (seed and standing taxonomy):
- D1 Viewer-not-library identity (INFERRED, idea.md §2/§9/§11)
- D2 Structural no-copy guarantee (INFERRED, idea.md §3/§13)
- D3 Two separated databases (INFERRED, idea.md §4.1/§6/§8)
- D4 Three-tier byte pipeline (INFERRED, idea.md §4.2/§5)
- D5 Shared SeekableSource abstraction (INFERRED, idea.md §4.3)
- D6 4 MB producer-consumer chunk buffer (INFERRED, idea.md §6/§7)
- D7 library.db tables and fields (INFERRED, idea.md §8)
- D8 Four UI surfaces and intent entries (INFERRED, idea.md §9)
- D9 Six Settings areas (INFERRED, idea.md §9.3)
- D10 Explicit non-goals (INFERRED, idea.md §11)
- D11 Three cleanup triggers (INFERRED, idea.md §6)
- D12 Format progressive behavior (INFERRED, idea.md §7.1)
- D13 Session UUID and hash backfill (INFERRED, idea.md §5.2/§7)
- D14 TAM concern-group taxonomy (INHERITED, question-taxonomy.md)

Round 1 (Q1–Q30, all expert defaults accepted except Q30 decided with note):
- D15 Flutter 3.41 + Kotlin channel (DELEGATED)
- D16 Minimum API 30 (DELEGATED)
- D17 P0 core format scope (DELEGATED)
- D18 WebView virtual asset loader for EPUB (DELEGATED)
- D19 MuPDF PDF engine — superseded by D53 (DELEGATED)
- D20 CFI EPUB locator (DELEGATED)
- D21 Full SHA-256 book identity (DELEGATED)
- D22 SQLite versioned migrations (DELEGATED)
- D23 Zero-copy byte integrity as primary success criterion (DELEGATED)
- D24 Edge tap + swipe page turns (DELEGATED)
- D25 System day/night + sepia theme (DELEGATED)
- D26 Bookmarks, highlights, notes (DELEGATED)
- D27 No INTERNET permission (DELEGATED)
- D28 Exclude library.db from Auto Backup (DELEGATED)
- D29 Metadata JSON export + Clear recents (DELEGATED)
- D30 Metadata-only recent rows (DELEGATED)
- D31 No stored secrets (DELEGATED)
- D32 Read-only ParcelFileDescriptor "r" (DELEGATED)
- D33 Validated bounded parser worker (DELEGATED)
- D34 Re-pick by hash for stale URIs (DELEGATED)
- D35 Stop at cache cap with notice (DELEGATED)
- D36 Empty state with file-manager hint (DELEGATED)
- D37 Detect external edits and offer reload (DELEGATED)
- D38 Include Tier 2 persistent folder grant (DELEGATED)
- D39 RAR4 + RAR5 via Junrar (DELEGATED)
- D40 Source deleted banner with buffered pages (DELEGATED)
- D41 Four surfaces with reader sheets (DELEGATED)
- D42 TalkBack + ≥48dp + dynamic type (DELEGATED)
- D43 ≤ 300 ms Tier 1 open-to-page-1 for 500 MB CBZ (DELEGATED)
- D44 Local-only diagnostic log viewer (DECIDED)

Round 2 (Q34–Q47, naming resolved at fixpoint):
- D45 Image-folder reading in place (DECIDED)
- D46 Local signed APK + repo until Stage 9 (DELEGATED)
- D47 Apache-2.0 with UnRAR notice (DECIDED)
- D48 Mirrored docs/ + feature-first lib/ (DELEGATED)
- D49 Local sweep script + GitHub Actions (DELEGATED)
- D50 Full TAM acceptance evidence bundle (DELEGATED)
- D51 User-toggleable format handlers (DELEGATED)
- D52 Generated fixtures + golden hashes (DELEGATED)
- D53 Pdfium via SeekableSource callbacks, replacing MuPDF (DELEGATED)
- D54 Name "Locus Reader", folder `LocusReader` (DECIDED)

Round 3 (cold review pass 1, dispositions in spec/review-findings.md):
- D55 No-copy AC scoped to book bytes; allow prefs/logs/sidecars (DECIDED)
- D56 Tier 3 progressive limits for sequential ZIP/PDF and cap (DECIDED)
- D57 Hash to EOF decoupled from chunk retention (DECIDED)
- D58 Static manifest claims with in-app toggle gating (DECIDED)
- D59 Feature-only 1:1 mapping; root prose exempt (DECIDED)
- D60 Deleted-source behavior split by tier (DECIDED)
- D61 Tier 2 tree-grant precedence and folder enumeration (DECIDED)
- D62 Apache-2.0 app code with UnRAR exception and APK notices (DECIDED)
- D63 Commons Compress ZipFile over SeekableByteChannel; no zip4j (DECIDED)
- D64 ACTION_OPEN_DOCUMENT_TREE entry flow (DECIDED)
- D65 Validate before any library.db write (DECIDED)
- D66 onTrimMemory restricted to closed/stale sessions (DECIDED)
- D67 session_uuid key with nullable id and merge on backfill (DECIDED)
- D68 Seekable-only external-edit detection checkpoints (DECIDED)
- D69 CI push and public release are Stage 9 gates (DECIDED)
- D70 Settings six areas with export and log viewer placed (DECIDED)
- D71 Per-format locator types (DECIDED)
- D72 Pre-freeze abstract shown and Oracle confirmed (DECIDED)

Round 4 (cold review pass 2, dispositions in spec/review-findings.md):
- D73 Exact tier precedence with reachable Tier 2 (DECIDED)
- D74 Incomplete-row matching key for re-pick (DECIDED)
- D75 Atomic re-key and annotation-preserving merge on backfill (DECIDED)
- D76 Five ACs completing §3 coverage (DECIDED)
- D77 Bounded 5 s wait beyond cache cap with notice (DECIDED)
- D78 Sequential-only Tier 3; ranged provider removed (DECIDED)
- D79 Throttled async external-edit hashing with D75 re-key (DECIDED)
- D80 Pinned Pdfium/Commons Compress artifacts and PT budgets (DECIDED)

Round 5 (cold review pass 3, Oracle-extended loop; dispositions in spec/review-findings.md):
- D81 Oracle extension of cold review to close remaining blockers/majors (DECIDED)
- D82 In-cap writer stall bound with "stream interrupted" error (DECIDED)
- D83 Re-pick matching via provider root + display name with confirmation (DECIDED)
- D84 Current-page-readable precondition qualified on displayed page (DECIDED)
- D85 Atomic edited-source re-key/migrate transaction with locator clamping (DECIDED)
- D86 ACs for Tier 2 selection and read-only Tier 2/3 mode (DECIDED)
- D87 App-owned Pdfium JNI shim bypassing `PdfiumCore` (DECIDED)

Round 6 (cold review pass 4, Oracle-extended loop; dispositions in spec/review-findings.md):
- D88 NULL-id rows re-linkable regardless of grantability; backfill absorption (DECIDED)
- D89 AC-23 qualified with 10 s stall abort (DECIDED)
- D90 Provider identity fields populated at open; re-pick match key (DECIDED)
- D91 All ACs single-claim (DECIDED)
- D92 ACs for atomic progress transaction and rollback (DECIDED)

Round 7 (cold review pass 5):
- D93 Split AC-29 and AC-48 into single claims (DECIDED)

## 7. Acceptance Criteria

- AC-1. Given any successful open, no new file containing book bytes is created outside `session.db`. (D2) (D55)
- AC-2. Given any successful open, the source file's SHA-256 is unchanged. (D32) (D23)
- AC-3. Given app preferences, local diagnostic log, and SQLite sidecar files, their presence does not violate AC-1. (D55) (D44)
- AC-4. Given a non-seekable stream, `session.db` exists in `cacheDir` while the book is open. (D4) (D6)
- AC-5. Given a reader close, `session.db` is absent afterward. (D11)
- AC-6. Given a process crash during Tier 3, the next app start deletes the stale `session_*.db`. (D11)
- AC-7. Given an active Tier 3 session, `onTrimMemory` does not delete its `session.db`. (D66)
- AC-8. Given a Tier 3 stream larger than the 256 MB cap, chunk retention stops at the cap. (D35) (D57)
- AC-9. Given a Tier 3 stream past the cap, SHA-256 hashing continues to EOF. (D57)
- AC-10. Given a Tier 3 stream at the cap, a bounded-cache notice is displayed. (D35) (D76)
- AC-11. Given a `VIEW` intent carrying a `content://` URI for an enabled format, the app opens directly into the Reader surface. (D8) (D58)
- AC-12. Given a seekable `content://` URI without a tree grant, the descriptor is opened with mode `"r"`. (D32) (D73)
- AC-13. Given a seekable CBZ, EPUB, PDF, TXT, HTML, or Markdown file, rendering occurs through `SeekableSource`. (D5) (D17) (D18) (D53)
- AC-14. Given a seekable P0 file open, no extracted copy of its bytes is written. (D18) (D53) (D63) (D55)
- AC-15. Given a seekable CBZ page jump, `ZipFile` over `SeekableByteChannel` returns the requested page without sequential extraction. (D63) (D80)
- AC-16. Given a valid CBR (RAR4 or RAR5) file, all pages are listed. (D39) (D47)
- AC-17. Given an EPUB, its XHTML/CSS renders in a WebView via a virtual asset loader over `SeekableSource`. (D18) (D5)
- AC-18. Given a PDF, its pages render through the pinned Pdfium `FPDF_LoadCustomDocument` JNI shim over `SeekableSource`. (D53) (D80) (D87)
- AC-19. Given a TXT, HTML, or Markdown file, its text renders progressively. (D12) (D17)
- AC-20. Given a granted tree URI for a directory of image files, its images render as an ordered paginated volume. (D45) (D64)
- AC-21. Given a purely sequential Tier 3 ZIP requiring bytes past the cap, a bounded-cache notice is shown. (D56) (D35)
- AC-22. Given a purely sequential Tier 3 ZIP requiring bytes past the cap, no pages render. (D56)
- AC-23. Given a `ChunkResolver` request for a chunk within the retained cap, the call blocks until the chunk is written or the 10 s in-cap stall abort fires. (D6) (D82) (D89)
- AC-24. Given a `ChunkResolver` wait longer than 5 s for a chunk beyond the retained cap, the wait aborts with a "page beyond cache cap" notice. (D77)
- AC-25. Given a post-cap wait abort while a page is displayed, that page stays readable. (D77) (D84)
- AC-26. Given a far-page jump during Tier 3 buffering, the current page stays readable while loading. (D12) (D35)
- AC-27. Given a Tier 3 open, `books.id` is backfilled with full-content SHA-256 after EOF. (D13) (D57) (D21)
- AC-28. Given a Tier 3 open ending before EOF, its `books.id` is NULL. (D67)
- AC-29. Given an incomplete Tier 3 row and a re-picked file matching by `authority + display_name` with `size`/`mtime` corroboration when available, "Re-pick file" offers to confirm the match. (D90) (D83)
- AC-30. Given duplicate content hashes after backfill, `books` rows are merged in one transaction. (D67) (D75)
- AC-31. Given a backfill merge, the latest progress is preserved. (D75)
- AC-32. Given a backfill merge, `bookmarks` and `annotations` are re-keyed from `session_uuid` to `id`. (D75)
- AC-33. Given an EPUB page turn, the stored CFI restores the same position after reopening. (D20) (D7)
- AC-34. Given a PDF, CBZ, CBR, or image-folder page turn, the stored page index restores the same position after reopening. (D71) (D7)
- AC-35. Given a TXT, HTML, or Markdown page turn, the stored character offset restores the same position after reopening. (D71) (D7)
- AC-36. Given a moved or renamed file, "Re-pick file" re-links the same SHA-256 `books.id`. (D34) (D21)
- AC-37. Given a moved or renamed file, "Re-pick file" restores progress. (D34) (D7)
- AC-38. Given a bookmark created in a book, it persists in `library.db`. (D26) (D7)
- AC-39. Given a highlight created in a book, it persists in `library.db`. (D26) (D7)
- AC-40. Given a note created in a book, it persists in `library.db`. (D26) (D7)
- AC-41. Given a seekable source modified externally, the app detects the hash change at an open or throttled page-turn checkpoint. (D68) (D79)
- AC-42. Given a detected external edit, the app offers reload. (D79) (D37)
- AC-43. Given a Tier 3 source deleted while open, buffered pages remain readable. (D60) (D40)
- AC-44. Given a Tier 1/2 source deleted while open, the next read shows an unrecoverable-source error. (D60)
- AC-45. Given a Tier 1/2 source deleted while open, metadata is retained. (D60)
- AC-46. Given an archive with path traversal, the whole archive is rejected. (D33) (D65)
- AC-47. Given a rejected archive, no `library.db` row is written. (D65) (D22)
- AC-48. Given a DRM-protected file, the app shows an unsupported-format error. (D10)
- AC-49. Given the installed APK, the manifest declares no `INTERNET` permission. (D27)
- AC-50. Given the app's runtime state, no secrets, keys, or tokens are stored. (D31)
- AC-51. Given `library.db`, no table or column stores book bytes. (D3)
- AC-52. Given `library.db`, Android Auto Backup excludes the file. (D28)
- AC-53. Given the shipped APK, `assets/THIRD_PARTY_NOTICES.md` contains the UnRAR notice. (D62) (D47)
- AC-54. Given Settings, metadata JSON export is available inside "clear recent books". (D29) (D70)
- AC-55. Given Settings, the local diagnostic log viewer is available inside "about / privacy". (D44) (D70)
- AC-56. Given Settings, no "import folder" control exists. (D9) (D10)
- AC-57. Given Settings, a format-handler toggle causes a disabled type arriving via `VIEW` to be rejected with an in-app error. (D58) (D51)
- AC-58. Given Settings, invoking "SD card access / folder grants" opens `ACTION_OPEN_DOCUMENT_TREE`. (D64) (D38)
- AC-59. Retired by D175 and D178; tree permissions are persisted in the v1.1 pinned-grants table. (D64) (D7) (D175) (D178)
- AC-60. Retired by D175 and D178; folder entry moves to the in-app SAF browser and pinned-grants row. (D64) (D175) (D178)
- AC-61. Retired by D175; Picker/Recents primary file entry opens the in-app SAF browser. (D8) (D36) (D175)
- AC-62. Given launcher entry with no recents, the empty state shows "Browse files" and "Browse folders" actions. (D36) (D175)
- AC-63. Given first launch, the one-time First-run banner is visible. (D8)
- AC-64. Given a first successful open, the First-run banner is permanently dismissed. (D8)
- AC-65. Given a Recently read row, it shows the title. (D30)
- AC-66. Given a Recently read row, it does not display the file path. (D30)
- AC-67. Given the Reader surface, tapping the center toggles the toolbar. (D24) (D41)
- AC-68. Given the Reader surface at 1x zoom, edge taps and horizontal swipes turn pages. (D24) (D187)
- AC-69. Given an open book, the chosen tier is fixed for the session. (D5) (D73) (D76)
- AC-70. Given the app, exactly four surfaces exist: Picker/Recents, Reader, Settings, and First-run banner. (D41) (D8)
- AC-71. Given the Reader surface, TOC and reader settings appear as sheets. (D41)
- AC-72. Given system night mode is enabled on first launch, the app still launches in dark mode. (D100) (D146) (D158)
- AC-73. Given Settings, exactly six areas are present. (D9) (D70) (D76)
- AC-74. Given a failure, an entry is written to the local-only diagnostic log. (D44)
- AC-75. Given accessibility inspection, all interactive controls have TalkBack labels. (D42)
- AC-76. Given accessibility inspection, all interactive touch targets are ≥48dp. (D42)
- AC-77. Given accessibility inspection, interactive controls respond to dynamic type. (D42)
- AC-78. Given the repository tree, every `docs/features/<feature>/` directory maps 1:1 to a `lib/features/<feature>/` directory. (D59) (D48)
- AC-79. Given `README.md`, it is the single index linking to canonical root prose and ADRs. (D59) (D48)
- AC-80. Given `docs/adr/`, every ADR cites at least one decision number from `spec/decisions.md`. (D48) (D14)
- AC-81. Given the test suite, generated fixtures produce golden SHA-256 checksums. (D52)
- AC-82. Given the repository, no binary book fixtures are committed. (D52)
- AC-83. Given `tool/sweep.sh`, static analysis passes locally. (D49)
- AC-84. Given `.github/workflows/ci.yml`, static analysis runs on push/PR. (D49) (D69)
- AC-85. Given `.github/workflows/ci.yml`, it does not publish automatically. (D49) (D69)
- AC-86. Given the evidence bundle, every AC is mapped to an executed flow, manual check, or recorded waiver. (D50)
- AC-87. Given an in-cap `ChunkWriter` stall or failure lasting > 10 s, a local "stream interrupted" error is shown. (D82)
- AC-88. Given a seekable child under a persistent tree grant, tier selection picks Tier 2 `PersistentSource`. (D73) (D86)
- AC-89. Given a Tier 2 or Tier 3 source, its descriptor is opened with mode `"r"`. (D32) (D86)
- AC-90. Given a reloaded edited source whose structure changed, locators are clamped to a valid local position. (D85)
- AC-91. Given a re-picked file with no confident match to an incomplete row, a fresh row is started and the incomplete row is left untouched. (D83) (D90)
- AC-92. Given any successful open, the source file's size is unchanged. (D32) (D23)
- AC-93. Given a seekable `content://` URI without a tree grant, `Os.lseek` confirms seekability. (D4)
- AC-94. Given a valid CBR (RAR4 or RAR5) file, all pages are rendered. (D39) (D47)
- AC-95. Given a granted tree URI for a directory of image files, no copy of its image bytes is written. (D45) (D55)
- AC-96. Given a user-confirmed reload of an externally edited source, the new bytes are validated before any `library.db` write. (D85) (D65)
- AC-97. Given a user-confirmed reload, `id`, bookmarks, and annotations are atomically migrated to the new SHA-256. (D85)
- AC-98. Given a disabled format arriving via `VIEW`, the app shows an unsupported-format error. (D58)
- AC-99. Given a format outside P0, the app shows an unsupported-format error. (D17)
- AC-100. Given an open book, format parsers receive only `SeekableSource`. (D5)
- AC-101. Given `tool/sweep.sh`, the test suite passes locally. (D49)
- AC-102. Given `tool/sweep.sh`, the secret audit passes locally. (D49)
- AC-103. Given `.github/workflows/ci.yml`, the test suite runs on push/PR. (D49) (D69)
- AC-104. Given `.github/workflows/ci.yml`, the secret audit runs on push/PR. (D49) (D69)
- AC-105. Given a bookmark created in a book, it is visible after reopening. (D26) (D7)
- AC-106. Given a highlight created in a book, it is visible after reopening. (D26) (D7)
- AC-107. Given a note created in a book, it is visible after reopening. (D26) (D7)
- AC-108. Given a Tier 3 source deleted while open, a "source unavailable" banner is shown. (D60) (D40)
- AC-109. Given a Tier 1/2 source deleted while open, progress is retained. (D60)
- AC-110. Given an archive with a decompression bomb, the whole archive is rejected. (D33) (D65)
- AC-111. Given the shipped APK, `assets/THIRD_PARTY_NOTICES.md` contains the Pdfium notice. (D62) (D80)
- AC-112. Retired by D175; the empty state shows "Browse files" and "Browse folders" instead of the file-manager hint. (D36) (D175)
- AC-113. Given a Recently read row, it shows the format. (D30)
- AC-114. Given a Recently read row, it shows progress. (D30)
- AC-115. Given `README.md`, it does not duplicate canonical root prose. (D59) (D48)
- AC-116. Given an incomplete Tier 3 row with NULL `id`, "Re-pick file"/resume is offered regardless of `last_uri` grantability. (D88)
- AC-117. Given re-opening a source matching an incomplete `session_uuid` row, the existing `session_uuid` is attached instead of creating a new row. (D88)
- AC-118. Given backfill where a complete row with the same SHA-256 exists, the incomplete row is absorbed into it transactionally. (D88) (D75)
- AC-119. Given any open, `authority` and `display_name` are recorded in `books`. (D90)
- AC-120. Given a page turn outside a Tier 3 pre-hash reopen window, progress and locator are written in one atomic transaction. (D22) (D7) (D92) (D190)
- AC-121. Given a `library.db` write failure, the transaction is rolled back without partial rows. (D22) (D44) (D92)
- AC-122. Given a backfill merge, existing bookmarks, highlights, and notes are unioned without loss. (D75)
- AC-123. Given user confirmation of a re-pick match, `books.id` is backfilled with the re-picked file's SHA-256. (D90) (D88)
- AC-124. Given a DRM-protected file, the app does not attempt decryption. (D10) (D33)

- AC-125. Given first launch with no saved preference, the dark theme is active by default. (D100)
- AC-126. Given Settings → Reading theme, sepia is selectable. (D101)
- AC-127. Given the Reader toolbar, the theme control switches the active theme. (D102)
- AC-128. Given Settings → Reading theme, the theme control switches the active theme. (D102)
- AC-129. Given dark mode, chrome uses midnight navy #0B1622. (D104) (D132)
- AC-130. Given dark mode, the reading page uses warm charcoal #161514. (D143)
- AC-131. Given dark mode, a #6E8291 border separates navy chrome from charcoal page. (D149)
- AC-132. Given the Picker and Settings backdrop, it is flat with a 1px bevel frame. (D106)
- AC-133. Given outer chrome frames, they use 2px raised bevels. (D109)
- AC-134. Given primary buttons, they use 1px bevel rectangles. (D108)
- AC-135. Given chrome panels, they are matte with 1px bevels. (D107)
- AC-136. Given notices, they use frosted glass with a 1px bevel. (D107)
- AC-137. Given the first-run banner, it is a framed notice with 1px bevel and gentle glass shine. (D114)
- AC-138. Given the Picker empty state, soft bokeh appears behind it. (D110)
- AC-139. Given the reading page, no decorative bokeh or ornament appears behind text. (D127) (D141)
- AC-140. Given UI chrome headings, they use a serif face. (D111)
- AC-141. Given UI controls, they use humanist sans typography. (D111)
- AC-142. Given reading content, it uses a serif book face. (D112)
- AC-174. Given reading content, its font size is adjustable. (D112)
- AC-143. Given dark or light mode, headers use a navy gradient. (D113) (D150)
- AC-175. Given dark or light mode, header titles are left-aligned. (D113) (D150)
- AC-144. Given sepia mode, the header uses bronze-bevel parchment. (D150)
- AC-145. Given the Reader toolbar, it is pinstriped. (D117)
- AC-146. Given an idle Reader, the toolbar auto-hides after ~3 s. (D116)
- AC-147. Given a hidden toolbar, tapping the center toggles it. (D116)
- AC-148. Given Recently read rows, they are inset wells. (D115)
- AC-176. Given Recently read rows, separators use 1px bevels. (D115)
- AC-149. Given Recently read rows, each shows a small format badge. (D115)
- AC-150. Retired by D180 and D201; covered individually by AC-65, AC-113, AC-114, AC-66, AC-204, and AC-205. (D30) (D115) (D180) (D201)
- AC-151. Given the Reader progress display, it shows a bar plus percentage in a framed badge. (D118)
- AC-152. Given Settings, its six areas are grouped beveled panels. (D119) (D133)
- AC-153. Given Settings, section headers are pinstriped. (D119) (D133)
- AC-154. Given Settings controls, checkboxes and radios are beveled. (D120) (D134)
- AC-155. Given Settings, exactly six areas are present. (D9) (D145)
- AC-156. Given light mode, chrome is Platinum silver/white. (D123) (D137)
- AC-157. Given sepia mode, the reading page is warm parchment. (D124) (D138)
- AC-158. Given sepia mode, its bevels use 1px bronze. (D124) (D138)
- AC-159. Given UI icons, they are custom 2-tone glossy skeuomorphic with 1px outline. (D125) (D139)
- AC-160. Given Settings, accent swatches appear inside the Reading theme area. (D145)
- AC-161. Given the accent setting, four swatches are offered with the enumerated per-surface-role hex values. (D148) (D159)
- AC-162. Given a chosen accent, the preference persists across all three themes. (D147)
- AC-163. Given no saved accent in dark mode, ice silver #B9C9D6 is active. (D130) (D147)
- AC-164. Given no saved accent in light or sepia, #2E4D63 is the body accent. (D147) (D159)
- AC-165. Given a theme or surface transition, the fade lasts 120–180 ms. (D121) (D135)
- AC-166. Given a control press, bevel inversion is shown. (D121) (D135)
- AC-167. Given animations, no spring physics are used. (D121) (D135)
- AC-168. Given any tap, no sound effect is played. (D122) (D136)
- AC-169. Given any theme and accent swatch, text contrast is ≥4.5:1 on every surface where that shade appears. (D126) (D140) (D148) (D159)
- AC-170. Given any theme and accent swatch, non-text contrast is ≥3:1. (D126) (D140) (D148) (D149) (D159)
- AC-171. Given this visual refresh, no flow, surface, or feature beyond theme, accent, and toolbar auto-hide is introduced. (D128) (D142) (D151)
- AC-172. Given a system night-mode change, the selected theme does not change. (D146)
- AC-173. Given light mode, the header gradient runs #0A246A→#1F5E9C. (D155) (D158)
- AC-177. Given the release APK, v1 JAR certificate entries (`META-INF/*.RSA` and `META-INF/*.SF`) are present. (D165) (D169)
- AC-178. Given `apksigner verify --verbose --min-sdk-version 23` on the release APK, v1 scheme verifies true. (D165)
- AC-179. Given `apksigner verify --verbose --min-sdk-version 23` on the release APK, v2 scheme verifies true. (D165)
- AC-180. Given `apksigner verify --verbose --min-sdk-version 23` on the release APK, v3 scheme verifies true. (D165)
- AC-181. Given `apksigner verify --print-certs` on the release APK, the signer certificate SHA-256 equals `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`. (D165) (D166)

- AC-182. Given Picker/Recents, its primary file entry opens an in-app SAF file browser. (D175)
- AC-183. Given the in-app file browser, it never copies chosen bytes. (D175) (D176)
- AC-184. Given the in-app file browser, it obtains only SAF URIs. (D175)
- AC-185. Given the in-app file browser, it uses Platinum inset wells. (D203)
- AC-186. Given the in-app file browser, it uses 1px bevels. (D203)
- AC-187. Given the in-app file browser, it uses a pinstripe header. (D203)
- AC-188. Given the in-app file browser, supported formats are listed. (D205)
- AC-189. Given the in-app file browser, image folders are listed. (D205)
- AC-190. Given the in-app file browser, disabled P0 formats appear dimmed. (D205)
- AC-191. Given a dimmed disabled P0 format, the reason names the Settings format-handler toggle. (D205)
- AC-192. Given Picker/Recents, pinned folders appear as a compact top row. (D178) (D204)
- AC-193. Given a pinned folder, its SAF tree grant is persisted in a metadata-only table. (D178)
- AC-194. Given the pinned-grants table, it is excluded from Auto Backup. (D178)
- AC-195. Given Material Files, its folder Open With menu offers Locus via a directory VIEW intent-filter. (D179)
- AC-196. Given the folder VIEW intent-filter, it claims only vnd.android.document/directory and tree URIs. (D206)
- AC-197. Given an incoming directory VIEW URI, its read permission is verified before any use. (D179)
- AC-198. Given an incoming directory VIEW URI, its scheme is content://. (D179)
- AC-199. Given a pinned folder grant, only FLAG_GRANT_READ_URI_PERMISSION is persisted. (D178) (D179)
- AC-200. Given a pinned folder grant, permission is persisted only after takePersistableUriPermission succeeds. (D178) (D179)
- AC-201. Given a revoked pinned grant, the pin is pruned from the table. (D179)
- AC-202. Given the in-app browser, its initial root is obtained via ACTION_OPEN_DOCUMENT_TREE or a pinned grant. (D175)
- AC-203. Given the in-app browser, it enumerates only SAF DocumentsContract children. (D175)
- AC-204. Given the in-app browser, it never resolves file paths. (D171) (D175)
- AC-205. Given Recently read, each grantable row shows a small left cover thumbnail. (D180) (D201)
- AC-206. Given a cover thumbnail, it is decoded from the book cover in memory. (D180)
- AC-207. Given cover art decoding, no cover bytes are written outside session.db or to any library.db column. (D176) (D180)
- AC-208. Given cover art decoding, it uses an "r"-only PFD through SeekableSource. (D176) (D180)
- AC-209. Given cover art decoding, it creates no image cache. (D176) (D180)
- AC-210. Given cover art decoding, it uses bounded ImageDecoder with a 2048 px longest-side ceiling. (D193) (D207)
- AC-211. Given cover art decoding, it has a 250 ms timeout. (D207)
- AC-212. Given cover art decoding, it skips on failure. (D207)
- AC-213. Given a Recently read row whose URI is not grantable, it shows no cover. (D181)
- AC-214. Given a Recently read row whose URI is not grantable, it offers Re-pick file. (D181)
- AC-215. Given an EPUB, reading uses continuous vertical scroll across spine items. (D182)
- AC-216. Given continuous EPUB scroll, spine items are loaded sequentially through the virtual asset loader over SeekableSource. (D183)
- AC-217. Given continuous EPUB scroll, no merged or extracted HTML is written to disk. (D176) (D183)
- AC-218. Given continuous EPUB scroll, the in-memory spine LRU window holds at most 4 spine documents or 4 MB of HTML and assets. (D183)
- AC-219. Given the EPUB platform view, cacheMode is LOAD_NO_CACHE. (D171) (D183)
- AC-220. Given the EPUB platform view, allowFileAccess is false. (D171) (D183)
- AC-221. Given the EPUB platform view, allowContentAccess is false. (D171) (D183)
- AC-222. Given the EPUB platform view, blockNetworkLoads is true. (D171) (D183)
- AC-223. Given a center tap on the EPUB WebView, the native platform view forwards it. (D184)
- AC-224. Given a forwarded center tap on the EPUB WebView, the Reader toolbar toggles. (D184)
- AC-225. Given the Reader toolbar progress badge, it is an interactive scrubber. (D185)
- AC-226. Given the scrubber, it lives inside the existing framed toolbar progress badge. (D202)
- AC-227. Given the scrubber, dragging jumps to the corresponding chapter or page index. (D185) (D189)
- AC-228. Given pinch zoom, it is enabled for CBZ. (D186)
- AC-229. Given pinch zoom, it is enabled for PDF. (D186)
- AC-230. Given pinch zoom, it is enabled for image folders. (D186)
- AC-231. Given pinch zoom, it is disabled for EPUB. (D186)
- AC-232. Given pinch zoom, the maximum zoom factor is 4x. (D208)
- AC-233. Given pinch zoom above 1x, edge taps and swipes pan the page instead of turning pages. (D187)
- AC-234. Given pinch zoom above 1x, double-tap resets zoom to 1x. (D187)
- AC-235. Given pinch zoom above 1x, an explicit button resets zoom to 1x. (D187)
- AC-236. Given on-demand zoom decode or PDF re-render, it is bounded by 4096 px per dimension. (D176) (D188)
- AC-237. Given on-demand zoom decode or PDF re-render, it is bounded by 16 MP per image in memory. (D176) (D188)
- AC-238. Given zoom decode, it writes no on-disk tile cache. (D176) (D188)
- AC-239. Given EPUB progress, it is the chapter ordinal plus intra-chapter scroll fraction on a 0.0 to 1.0 scale. (D189)
- AC-240. Given a Tier 3 reopen, saved progress is preserved until the content hash resolves. (D190)
- AC-241. Given a Tier 3 buffer cap overflow, an actionable notice is shown. (D200)
- AC-242. Given a Recently read reopen with generic MIME, stored books.format is used as a fallback. (D191)
- AC-243. Given a reopen, read-only magic sniffing identifies P0 containers when MIME and name are inconclusive. (D191)
- AC-244. Given a reopen whose URI grant is missing, GRANT_MISSING is reported instead of UNSUPPORTED_FORMAT. (D191)
- AC-245. Given an EPUB XML parse, any <!ENTITY declaration is rejected before parsing. (D192) (D211)
- AC-246. Given an EPUB XML parse, any DOCTYPE with an internal subset is rejected before parsing. (D192) (D211)
- AC-247. Given an EPUB XML parse, a standalone DOCTYPE prolog is a DOCTYPE without an internal subset including PUBLIC and SYSTEM identifiers. (D211)
- AC-248. Given an EPUB XML parse, a standalone DOCTYPE prolog is removed whole by one linear-time pass scanning at most 64 KiB per document. (D211)
- AC-249. Given an EPUB XML parse, a removed DOCTYPE external identifier is discarded without fetch or resolution. (D211)
- AC-250. Given an EPUB XML parse, the stripped buffer fails closed on any residual DOCTYPE or ENTITY declaration. (D211)
- AC-251. Given an EPUB XML parse, the stripped buffer fails closed on any undefined entity reference. (D211)
- AC-252. Given an EPUB XML parse, entity expansion is disabled. (D211)
- AC-253. Given an EPUB XML parse, the EntityResolver is empty. (D211)
- AC-254. Given an EPUB XML parse, the decode byte cap is 8 MB per document. (D211)
- AC-255. Given a WebP CBZ page, it is decoded via Android ImageDecoder with a 2048 px longest-side ceiling. (D193)
- AC-256. Given a WebP image-folder image, it uses the same bounded ImageDecoder path as CBZ WebP. (D193)
- AC-257. Given a WebP cover image, it uses the same bounded ImageDecoder path as CBZ WebP. (D193)
- AC-258. Given a PDF reader session, one read-only Pdfium document stays open for the session. (D194)
- AC-259. Given a PDF reader session, the Pdfium document closes on session end. (D194)
- AC-260. Given a page-turn load, the loading indicator overlays a fixed-size page viewport. (D195)
- AC-261. Given an AZW3 file, the app reports unsupported format. (D197)
- AC-262. Given an AZW3 file, the app does not attempt decryption. (D197)
- AC-263. Given the four surfaces constraint, Picker/Recents, Reader, Settings, and First-run banner remain the only surfaces. (D198)
- AC-264. Given zoom controls, TalkBack exposes a zoom-in action. (D199)
- AC-265. Given zoom controls, TalkBack exposes a zoom-out action. (D199)
- AC-266. Given zoom controls, TalkBack exposes a zoom-reset action. (D199)
- AC-267. Given zoom controls, touch targets are 48dp. (D199)
- AC-268. Given the scrubber, TalkBack exposes slider semantics. (D199)
- AC-269. Given the scrubber, touch targets are 48dp. (D199)
- AC-270. Given the v1.1 corpus gate, every file listed in the local hash manifest under LOCUS_CORPUS_ROOT is exercised locally with per-file PASS conditions. (D173) (D196)
- AC-271. Given committed test fixtures, no user corpus binaries are committed. (D171) (D196)
- AC-272. Given the v1.1 pre-release eligibility gate, cold review has a green receipt. (D172) (D177)
- AC-273. Given the v1.1 pre-release eligibility gate, the correctness audit swarm has a green receipt. (D172) (D177)
- AC-274. Given the v1.1 pre-release eligibility gate, the security audit swarm has a green receipt. (D172) (D177)
- AC-275. Given the v1.1 pre-release eligibility gate, the local corpus gate has a green receipt. (D196)

## 8. Performance Targets

- PT-1. Tier 1 open-to-page-1 for a 500 MB CBZ on a local SD card is ≤ 300 ms. (D43)
- PT-2. Tier 1 open-to-page-1 for a 5 MB EPUB is ≤ 150 ms. (D12) (D80)
- PT-3. Tier 3 progressive open-to-page-1 for a head-first text file or linearized PDF over a moderate stream is ≤ 800 ms; sequential ZIP requires a full buffer up to the 256 MB cap. (D12) (D56) (D78) (D80)
- PT-4. Chunk size is 4 MB and the default session cache cap is 256 MB. (D6) (D9)
- PT-5. Full-content SHA-256 hashing of a seekable 500 MB file completes in ≤ 2 s on local storage. (D21) (D80)
- PT-6. Tier 3 far-page jumps keep the current page rendered while waiting on missing chunks. (D12)

## 9. Design Conventions

- DC-1. Project name is "Locus Reader"; the working folder is `LocusReader`; package id is `dev.jjjarder.locusreader`. (D54)
- DC-2. Visual identity is quiet and bookish: high-contrast typography, generous margins, no library chrome, and small in-memory left cover thumbnails in Recently read superseding the no-cover-thumbnail rule. (D1) (D41) (D180) (D201)
- DC-3. Themes are dark (default), light, and sepia; the user can switch in Reader toolbar or Settings (D100 supersedes the system default in D25). (D25) (D100) (D101) (D102)
- DC-4. Interactive touch targets are ≥ 48dp and adapt to dynamic type. (D42)
- DC-5. Every screen has TalkBack labels and a clear empty, loading, and error state. (D42) (D36)
- DC-6. Canonical prose lives in root `docs/`; `README.md` links to each document without duplicating its content. (D59)
- DC-7. Feature module names are feature-first and mirror `docs/features/` 1:1. (D59)
- DC-8. Kotlin and Dart code uses one formatting pass enforced by the analyzer; comments explain why and invariants, never narration or changelogs. (D49)
- DC-9. Every ADR cites one or more decision numbers from `spec/decisions.md`. (D48)
- DC-10. Error copy names the recovery action (for example "Re-pick file"), never blames the user. (D34) (D36)
- DC-11. Third-party license notices are embedded as `assets/THIRD_PARTY_NOTICES.md` and mirrored in `docs/THIRD_PARTY_NOTICES.md`. (D62)
- DC-12. The app's own source is licensed under Apache-2.0, with Junrar as an explicitly noted UnRAR-licensed third-party exception. (D62) (D47)
- DC-13. Native rendering dependencies are pinned to exact coordinates in `android/app/build.gradle.kts`, with the Pdfium JNI shim owned by this app loading `libmodpdfium.so`. (D80) (D87) (D96)

- DC-14. Platinum-first nostalgic minimalism: 2px raised outer chrome frames, 1px bevel inner frames and buttons, navy gradient title bar in dark/light and bronze-bevel parchment header in sepia, pinstriped reader/settings headers, matte chrome with frosted glass in notices only, empty-state bokeh only. (D106) (D107) (D108) (D109) (D110) (D113) (D117) (D119) (D131) (D144) (D150) (D152) (D157)
- DC-15. Dark launch default with charcoal reading paper (#161514) separated by #6E8291 border from midnight-navy chrome (#0B1622); light Platinum silver/white and sepia bronze-bevel parchment remain toggleable. (D100) (D101) (D104) (D123) (D124) (D132) (D137) (D138) (D143) (D149)
- DC-16. One global AA-safe accent swatch (Ice default: #B9C9D6 dark, #2E4D63 light/sepia body, #D9E7F2 light header, #1F3A4D sepia header) configured inside Settings → Reading theme, never a fixed brand hue or seventh settings area. (D105) (D126) (D129) (D130) (D140) (D144) (D145) (D147) (D159)
- DC-17. Serif headings + humanist sans controls, custom 2-tone glossy skeuomorphic icons with 1px outline, beveled checkboxes/radios, inset recents wells with format badge, framed progress bar + percentage. (D111) (D115) (D118) (D120) (D125) (D139)
- DC-18. Quiet 120–180 ms fades with pressed-bevel inversion, no spring, no tap sounds; WCAG AA contrast in every theme and accent. (D121) (D122) (D126) (D135) (D136) (D140)

- DC-19. Generous breathing room and airy hierarchy: shared toolbar-height/inset constants, ≥24dp system-bar clearance in both toolbar states, 12dp heading→content and 24dp between sections, 8–12dp between framed rows, 20sp serif w600 app-bar headings, 18sp serif w600 section/banner titles, 13sp helper copy, 16sp/1.55 adjustable serif reading face, single bevel per section/notice, 8dp gaps between adjacent toolbar buttons, and equal-width accent tiles. (D160) (D161) (D162)

- DC-20. Spotless UI/UX hygiene: every interactive and static control uses LocusTokens and LocusChromeMetrics exclusively (single bevel, declared type scale, AA-safe state contrast, square bevel dialogs); every surface exposes TalkBack actions and ≥3:1 non-text contrast; no dead widgets, unused constants, finding-ID changelog comments, or stale docs. (D163) (D164)

- DC-21. v1.1 chrome extensions: Platinum inset-well in-app browser, small left cover thumbnails in Recently read, interactive scrubber inside the framed progress badge, zoom reset control, and compact pinned-folder row, with no new surface. (D178) (D180) (D185) (D187) (D198) (D201) (D202) (D203) (D204)

## 10. Open Questions

None.
