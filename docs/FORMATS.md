# Format Coverage

P0 scope is EPUB, PDF, CBZ, CBR, TXT/HTML/Markdown, and loose image folders.
P1/P2 formats (MOBI, AZW3, FB2, DJVU, DOCX, ODT, RTF) and DRM decryption are
out of scope; unsupported, disabled, and DRM-protected inputs produce an
unsupported-format error without decryption attempts. (D17) (D10) (NG-7)
(AC-48) (AC-99) (AC-124)

The static `<intent-filter>` claims the MIME types and extensions below;
Settings format-handler toggles gate in-app `VIEW` handling only and cannot
change OS Sharesheet visibility. (D58) (D51) (AC-57) (AC-98)

## P0 matrix

| Format | Claimed MIME / extension | Rendering bridge | Locator |
|---|---|---|---|
| EPUB | `application/epub+zip`, `.epub` | Android WebView with virtual asset loader over `SeekableSource`; no extracted on-disk copy (D18) (AC-14) (AC-17) | CFI (D20) |
| PDF | `application/pdf`, `.pdf` | App-owned JNI shim linking `libmodpdfium.so` from `io.github.oothp:pdfium-android:1.9.5-beta01`; `FPDF_LoadCustomDocument` with `m_GetBlock` backed by `SeekableSource.read` on a background worker; `PdfiumCore` is not used (D53) (D80) (D87) (AC-18) | Page index (D71) |
| CBZ | `application/vnd.comicbook+zip`, `.cbz` | `org.apache.commons:commons-compress:1.28.0` `ZipFile` over a `SeekableByteChannel` adapter backed by `SeekableSource`; zip4j is not used (D63) (D80) (AC-15) | Page index (D71) |
| CBR | `application/vnd.comicbook-rar`, `.cbr` | Junrar, RAR4 and RAR5; UnRAR notice shipped in the APK (D39) (D47) (D62) (AC-16) (AC-94) | Page index (D71) |
| TXT / HTML / Markdown | `text/plain`, `text/html`, `text/markdown`, `.txt`, `.html`, `.htm`, `.md` | Progressive text streams (D12) (D17) (AC-19) | Character offset (D71) |
| Image folder | Direct local folder via file manager, or granted SAF tree URI (`ACTION_OPEN_DOCUMENT_TREE`) | Direct folders list `File` children; SAF folders enumerate `DocumentsContract` children of the current document id; images render in filename order with `ComicInfo.xml` precedence, decoded in place through read-only descriptors with no copy (D45) (D61) (D64) (D257) (D316) (D317) (AC-20) (AC-95) (AC-599) (AC-600) (AC-657) (AC-658) | Page index (D71) |

Tier selection and `SeekableSource` mechanics are specified in
[ARCHITECTURE.md](ARCHITECTURE.md). Reading theme and accent preferences are
chrome-only visual settings; they do not alter format detection, parsing, or
locator formats. (D100) (D147) (AC-171)

## Progressive behavior by format

Tier 1 and Tier 2 expose random access over the whole source, so every P0
format reads directly at the required offsets. (D5) (D73)

Tier 3 is sequential-only: `ChunkWriter` fills `session.db` from the start while
`ChunkResolver` blocks on needed chunks. (D78) (D6) Format eligibility on Tier 3
is governed by whether required byte ranges are head-first:

| Format | Tier 3 behavior | Decision |
|---|---|---|
| TXT, HTML, Markdown | Progressive; first screen renders as early chunks arrive | (D12) (D17) (D78) |
| PDF (linearized) | Progressive; page 1 bytes and cross-reference data are head-first | (D12) (D78) |
| PDF (non-linearized) | Full buffer; cross-reference table is at the tail. No pages render when required bytes exceed the cap | (D12) (D56) (AC-22) |
| CBZ, CBR (sequential ZIP/RAR) | Full buffer; archive directory is at the tail. No pages render when required bytes exceed the cap | (D56) (D78) (AC-21) (AC-22) |
| EPUB | Full buffer; ZIP central directory is at the tail | (D12) (D56) (D78) |
| Image folder | Enumerated from a direct local folder or a granted SAF tree; children are resolved through read-only descriptors (Tier 1/2) with no copy | (D45) (D61) (D316) |

D12's seed expectation of progressive CBZ/CBR on Tier 3 is refined by D56 for
purely sequential streams; random-access ZIP page jumps remain direct on
Tier 1/2. (D12) (D56) (D63) (PT-1)

## Cap limits

| Limit | Value | Effect on rendering | Decision |
|---|---|---|---|
| Chunk size | 4 MB | Unit of `ChunkResolver` wait and `session.db` row | (D6) (PT-4) |
| Default session cache cap | 256 MB (configurable in Settings) | Chunk retention stops at cap with a bounded-cache notice; hashing continues to EOF; head-first pages already buffered stay readable | (D9) (D35) (D57) (AC-8) (AC-10) |
| Beyond-cap chunk wait | 5 s | Wait aborts with "page beyond cache cap"; displayed page stays readable only if a page is displayed | (D77) (D84) (AC-24) (AC-25) |
| In-cap writer stall/failure | 10 s | Aborts with "stream interrupted"; displayed page stays readable, otherwise error shown in empty reader state | (D82) (D84) (AC-87) |
| Sequential ZIP / non-linearized PDF beyond cap | 256 MB | Bounded-cache notice, no pages rendered, metadata retained | (D56) (D35) (AC-21) (AC-22) |
| Ranged or HTTP-range tier | None | No fourth tier; non-seekable sources use `session.db` only | (D78) (D27) |

## Archive validation

Archive entry counts, uncompressed sizes, and entry paths are validated against
traversal and decompression bombs in a bounded worker before rendering or any
metadata write; invalid archives are rejected whole and write no `library.db`
row. (D33) (D65) (AC-46) (AC-47) (AC-110) Performance budgets are listed in
[ARCHITECTURE.md#validation-and-budgets](ARCHITECTURE.md#validation-and-budgets).

## Reading modes (v1.4)

Recently read cover thumbnails decode in memory with a 384 px bounded target under the 2048 px ceiling on the plugin worker, with a 5000 ms Flutter envelope and up to two retry attempts on transient failure, and never write cover bytes to disk. (D207) (D375)

Every supported format offers the global Horizontal and Vertical modes, defaulting to Vertical. Horizontal mode fits one page, turns instantly by edge tap or horizontal swipe, ignores vertical drag, and uses a bounded three-entry in-memory prefetch cache for immediate adjacent-page swaps in image-bearing formats. Vertical mode lays paged formats out as a continuous vertical list fitted to viewport width with lazy sequential append, keeps EPUB continuous vertical chapter scroll, turns instantly on horizontal swipe, follows vertical drag naturally, and disables left/right edge taps. EPUB Horizontal mode disables vertical drag; EPUB Vertical mode keeps native vertical scrolling with eager WebView gestures. All horizontal slide animations are removed. Horizontal-mode image formats use the active reading theme's page token for the reading background. Vertical-mode image loading serializes bridge requests around the viewport center and protects visible cached pages from eviction. Text formats EPUB, TXT, HTML, and Markdown use the global serif text size, line spacing, and side padding settings. HEIC and HEIF join the image-folder formats recognized by directory classification and rendering. (D323) (D324) (D325) (D326) (D337) (D340) (D341) (D355) (D356) (D366) (D369) (D393)
