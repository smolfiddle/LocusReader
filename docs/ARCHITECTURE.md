# Architecture

Locus Reader is a Flutter 3.41 Android application (min API 30) with a Kotlin
platform layer bridging Android document providers, SQLite, and native render
engines. (D15) (D16) (D54)

```
VIEW intent / ACTION_OPEN_DOCUMENT / ACTION_OPEN_DOCUMENT_TREE / launcher
        │
        ▼
Flutter UI (lib/) — features: picker_recent, reader, settings, first_run
        │  LocusBridge over MethodChannel("locus/bridge")
        ▼
Kotlin platform layer (android/app/src/main/kotlin/dev/jjjarder/locusreader/)
  source/  DirectSource │ PersistentSource │ ChunkResolver
  session/ ChunkWriter │ SessionDb │ CleanupSweep
  render/  EpubRenderer │ PdfiumBridge │ ArchiveRenderer
  meta/    LibraryDb (SQLite + versioned migrations)
        │
        ├─ SeekableSource (read/size) → read-only PFD / tree child
        ├─ DocumentsContract → granted tree enumeration (image folders)
        └─ cacheDir/session.db (Tier 3 bytes only)
```

`lib/core/` holds contracts, errors, local logging, theme, chrome widgets,
custom icons, and shared message cards (`chrome.dart`, `icons.dart`,
`message_cards.dart`); `lib/features/` is mirrored 1:1 by `docs/features/`.
(D59) (AC-78)

## Byte-source tiers

`SeekableSource` is the sole byte interface given to format parsers:

```kotlin
interface SeekableSource {
    fun read(offset: Long, length: Int): ByteArray
    fun size(): Long
}
```

(D5) (AC-100)

Tier precedence is decided once per open and is fixed for the session; parsers
never branch on tier. (D4) (D73) (AC-69) Every descriptor is obtained with
`ContentResolver.openFileDescriptor(uri, "r")`; no path passes `"w"`, `"rw"`,
`"wt"`, or `"rwd"`. (D32) (D86) (AC-12) (AC-89) (AC-92)

| Tier | Selection condition | Implementation | Seekability probe |
|---|---|---|---|
| 1 — Direct | Seekable descriptor, no tree grant | `DirectSource` over the PFD | `Os.lseek(fd, 0, SEEK_CUR)` (D4) (AC-93) |
| 2 — Persistent | Seekable child under a persistent tree grant | `PersistentSource` resolving the child PFD | `Os.lseek` on each child PFD (D61) (D73) (AC-88) |
| 3 — Chunked | Non-seekable stream | `ChunkResolver` over `session.db` | Sequential stream only (D5) (D78) |

There is no fourth tier: ranged-provider and HTTP-range fetching are excluded.
(D78) Tree-grant enumeration for image folders is a `DocumentsContract` service,
not a `SeekableSource`. (D61)

## Two databases

| Database | Location | Lifetime | Contents |
|---|---|---|---|
| `library.db` | App internal data dir | Permanent | Metadata only: no `books`, `bookmarks`, or `annotations` column stores book bytes (D3) (D7) (AC-51) |
| `session.db` | `cacheDir` | Disposable, deleted on book close | Chunked bytes of the currently open book only (D3) (D11) (AC-4) |

`library.db` schema: (D7) (D67) (D90)

- `books`: `session_uuid TEXT PRIMARY KEY`, `id TEXT` (nullable full-content
  SHA-256 until backfill), `last_uri TEXT`, `folder_grant TEXT`,
  `authority TEXT`, `display_name TEXT`, `provider_root TEXT` (nullable),
  `format TEXT`, `title TEXT`, `size INTEGER`, `mtime INTEGER`,
  `progress REAL` (0.0–1.0), `locator TEXT`, `last_opened INTEGER`.
- `bookmarks`: `book_id TEXT`, `locator TEXT`, `note TEXT`, `created_at INTEGER`.
- `annotations`: `book_id TEXT`, `locator TEXT`, `highlight TEXT`,
  `note TEXT`, `created_at INTEGER`.

`book_id` holds `session_uuid` until hash backfill, then `id`. (D7) (D26) (D75)
Schema changes use versioned SQLite migrations with a tested upgrade path;
drop-and-recreate is forbidden. (D22) (AC-121) `library.db` is excluded from
Android Auto Backup (D28) (AC-52). Archive and source validation completes
before any `library.db` write; failed writes roll back atomically. (D65) (D22)

`session.db` has one table `chunks(chunk_index INTEGER PRIMARY KEY,
data BLOB NOT NULL)` and pragmas `journal_mode = OFF`, `synchronous = OFF`,
`temp_store = MEMORY`. (D6)

## Progressive buffer and cleanup

`ChunkWriter` streams a non-seekable source on a bounded background worker into
4 MB rows; `ChunkResolver` returns immediately for available chunks and blocks
only on missing in-cap chunks. (D6) (D33) (D35) (D82) (D89) (AC-23)

| Limit / event | Behavior | Decision |
|---|---|---|
| Chunk size | 4 MB; default session cache cap 256 MB, configurable in Settings | (D6) (D9) (PT-4) |
| Cap reached | Stop retaining chunks, display bounded-cache notice, continue reading to EOF solely for SHA-256 hashing | (D35) (D57) (AC-8) (AC-9) (AC-10) |
| Wait > 5 s for chunk beyond cap | Abort with "page beyond cache cap"; keep current page readable only if a page is displayed | (D77) (D84) (AC-24) (AC-25) |
| In-cap writer stall/failure > 10 s | Abort with local "stream interrupted"; displayed page stays readable, otherwise error in empty reader state | (D82) (D84) (AC-87) |
| Far-page jump while buffering | Keep current page rendered with loading indicator | (D12) (D35) (PT-6) (AC-26) |

`session.db` deletion triggers and active-session protection are specified in
[PRIVACY.md#session-byte-deletion](PRIVACY.md#session-byte-deletion).

Deleted-source degradation is tier-specific: Tier 3 keeps buffered pages
readable under a "source unavailable" banner; Tier 1/2 reports an
unrecoverable-source error on the next read while retaining metadata and
progress. (D60) (D40) (AC-43) (AC-44) (AC-45) (AC-108) (AC-109)

## Identity, metadata, and locators

Primary identity is SHA-256 of full byte content. (D21) Seekable opens hash in
the background and upsert `library.db` only after validation. (D65) Tier 3
opens create a `session_uuid` first and backfill `id` after EOF; backfill and
merge run in one transaction that re-keys `bookmarks`/`annotations` from
`session_uuid` to `id`, unions entries, and preserves latest progress. (D13)
(D57) (D67) (D75) (AC-27) (AC-30) (AC-31) (AC-32) (AC-122)

Every open records `authority`, `display_name`, nullable `provider_root`, and
`size`/`mtime` when exposed; incomplete NULL-`id` rows offer "Re-pick file"/resume
regardless of `last_uri` grantability. (D90) (D88) Re-pick matches by `id`, then
`authority + display_name` with `size`/`mtime` corroboration and user
confirmation; with no confident match it starts a fresh row and leaves the old
row untouched, superseding the unusable `last_uri + size + mtime` key in D74
and the tree-only `provider_root` key in D83. (D34) (D88) (D90) (AC-29)
(AC-36) (AC-91) (AC-116) (AC-117) (AC-123)

Page turns write `progress` and `locator` in one atomic transaction. (D7)
(D22) (D92) (AC-120)

Seekable external edits are detected by asynchronous, throttled full hashing
(at most once per 5 s) at open and page-turn checkpoints. (D37) (D68) (D79)
User-confirmed reload validates the new bytes first, atomically migrates `id`,
`bookmarks`, and `annotations` to the new SHA-256 (merging via D75 when present),
and retains locators only if structure is unchanged or clamps them locally.
(D85) (D65) (AC-41) (AC-42) (AC-90) (AC-96) (AC-97) Tier 3 streams are
immutable once consumed; edits are detected on reopen. (D68)

| Format family | Locator | Decision |
|---|---|---|
| EPUB | CFI | (D20) (AC-33) |
| PDF, CBZ, CBR, image folders | Page index | (D71) (AC-34) |
| TXT, HTML, Markdown | Character offset | (D71) (AC-35) |

## Four surfaces

Exactly four surfaces exist: Picker/Recents, Reader, Settings, and a one-time
First-run banner. (D8) (D41) (AC-70) Table of contents and reader display
controls appear as sheets, not surfaces. (D41) (AC-71) Surface contracts and
states live in `docs/features/`:
[picker_recent](features/picker_recent/README.md),
[reader](features/reader/README.md),
[settings](features/settings/README.md),
[first_run](features/first_run/README.md).

## Visual tokens and appearance state (D100–D159)

`lib/core/theme.dart` resolves every color from a `ReadingTheme` (`dark`,
`light`, `sepia`) and one global `LocusAccent` (`ice`, `slateBlue`,
`mutedLavender`, `warmBronze`) via `resolveLocusTokens`, returning `LocusTokens`
for chrome, page, header gradient, on-surface text, accent shades, bevels,
separation border, and progress track. `buildLocusTheme` derives `ThemeData`
from those tokens; system night-mode changes never alter the selected theme.
(D100) (D146) (D159) (AC-125) (AC-172)

Launch default is dark with the ice swatch; system-follow is retired. (D100)
(D130) (D146) Themes switch from the Reader toolbar and Settings → Reading
theme, and one global accent preference applies to all three themes. (D102)
(D147) (AC-126) (AC-127) (AC-128) (AC-162)

| Theme | Chrome | Page | Header | Outline / separation |
|---|---|---|---|---|
| Dark | `#0B1622` midnight navy | `#161514` warm charcoal | `#0A246A`→`#153A63` navy gradient | `#6E8291` (4.57:1 on both dark surfaces) |
| Light | `#E6E9ED` Platinum silver/white | `#F5F7FA` | `#0A246A`→`#1F5E9C` navy gradient | `#6B7B8A` outline, `#7D8B98` separation |
| Sepia | `#E8D9BE` parchment | `#F3E7D1` | `#D9C3A0` bronze-bevel parchment | `#8A5A2B` bronze bevel |

(D104) (D123) (D124) (D132) (D137) (D138) (D143) (D149) (D150) (D155)
(AC-129) (AC-130) (AC-131) (AC-156) (AC-157) (AC-158) (AC-173)

Verified AA-safe swatch shades by surface role (D159 supersedes D148/D155
numeric thresholds): (D159) (AC-161) (AC-163) (AC-164) (AC-169) (AC-170)

| Accent | Dark surface | Light/sepia body | Light header | Sepia header |
|---|---|---|---|---|
| Ice (default) | `#B9C9D6` | `#2E4D63` | `#D9E7F2` | `#1F3A4D` |
| Slate Blue | `#8FC2E8` | `#1F4E75` | `#C7E2F7` | `#1A3E5E` |
| Muted Lavender | `#BDB4E8` | `#544785` | `#E0D9F7` | `#3D3363` |
| Warm Bronze | `#E0B58A` | `#6B421C` | `#F3DEC2` | `#5A3616` |

Every shade meets ≥4.5:1 text contrast on its intended surfaces; dark shades ≥9.4:1,
body shades ≥4.69:1 on light/sepia chrome, page, and sepia header, light-header
shades ≥4.92:1 across `#0A246A`→`#1F5E9C`, and sepia-header shades ≥6.21:1 on
`#D9C3A0`. (D159)

Design conventions DC-14–DC-18 in `spec/spec.md` govern the chrome kit in
`lib/core/chrome.dart` and `lib/core/icons.dart`: 2px raised outer chrome
frames, 1px bevel inner frames/buttons/matte panels, frosted glass in notices
and the first-run banner only, empty-state bokeh only (never behind reading
text), pinstriped reader toolbar and grouped Settings section headers, serif
headings with humanist sans controls and adjustable serif reading content,
custom 2-tone glossy skeuomorphic icons with 1px outline, beveled
checkboxes/radios, inset recents wells with format badge, framed progress bar
plus percentage, quiet 120–180 ms fades with pressed-bevel inversion, no
spring physics, and no tap sounds. (DC-14) (DC-15) (DC-16) (DC-17) (DC-18)

`LocusController` owns `_readingTheme` and `_accent`, exposes `tokens`, and
persists both through `LocusAppearanceStore` on the single `locus/bridge`
channel (`readingTheme`/`setReadingTheme`, `accent`/`setAccent`), backed by
`library.db` settings; absent stored preferences fall back to dark/ice.
(D100) (D147) (D162) (D95)

## MethodChannel contract

`lib/core/contracts.dart` defines the frozen `LocusBridge` interface used by all
features; no feature calls `MethodChannel` directly. (D15) The channel name is
`locus/bridge`. Errors arrive as `PlatformException` and are mapped to
`LocusBridgeException(code, message)` with action-oriented copy. (DC-10) (D34)

| Method | Arguments | Result |
|---|---|---|
| `open` | `uri`, `treeGrant?` | `sessionId`, `sessionUuid`, `tier`, `format`, `title`, `pageCount`, `progress`, `locator`, `notice?`, `error?` |
| `getPage` | `sessionId`, `pageIndex` | `kind` (`image`\|`html`\|`text`), `data`, `locator`, `progress`, `width`, `height`, `chapter?`, `notice?` |
| `getToc` | `sessionId` | `entries: [{title, locator}]` |
| `updateProgress` | `sessionId`, `progress`, `locator` | empty map |
| `toggleBookmark` | `sessionId`, `locator`, `note?` | `bookmarked` |
| `addAnnotation` | `sessionId`, `locator`, `highlight`, `note?` | empty map |
| `getAnnotations` | `sessionId` | `annotations: [{locator, highlight, note, createdAt}]` |
| `close` | `sessionId` | empty map |
| `recents` | — | `books: [BookRecord]` |
| `exportMetadata` | — | `json` |
| `clearRecents` | — | empty map |
| `takeTreeGrant` | — | `treeGrant?` |
| `enabledFormats` | — | `formats: [...]` |
| `setEnabledFormats` | `formats` | empty map |
| `logs` | — | `lines: [...]` |
| `repick` | `sessionUuid`, `newUri` | merge/match result map |
| `reload` | `sessionId` | reload result map |
| `pickFile` | — | `uri?` |
| `bannerDismissed` | — | `dismissed` |
| `setBannerDismissed` | — | empty map |
| `setCacheCap` | `cacheCapMb` | `cacheCapMb` |
| `getCacheCap` | — | `cacheCapMb` |
| `pageForLocator` | `sessionId`, `locator` | `pageIndex` |
| `isBookmarked` | `sessionId`, `locator` | `bookmarked` |
| `readingTheme` / `setReadingTheme` | `value` on set | `value` (`dark`\|`light`\|`sepia`) / `ok` |
| `accent` / `setAccent` | `value` on set | `value` (`ice`\|`slateBlue`\|`mutedLavender`\|`warmBronze`) / `ok` |

`tier` is reported for diagnostics only (`DIRECT`, `PERSISTENT`, `CHUNKED`) and
is never consumed by parsers. (D5) (D73) `locus/EpubView` is the platform view
type hosted by `EpubRenderer`. (D18)

## Validation and budgets

Archive validation rules are specified in
[FORMATS.md#archive-validation](FORMATS.md#archive-validation).

| Target | Budget | Decision |
|---|---|---|
| Tier 1 open-to-page-1, 500 MB CBZ on local SD | ≤ 300 ms | (D43) (PT-1) |
| Tier 1 open-to-page-1, 5 MB EPUB | ≤ 150 ms | (D12) (PT-2) (D80) |
| Tier 3 head-first open-to-page-1 | ≤ 800 ms | (D12) (PT-3) (D80) |
| Seekable full-content SHA-256 of 500 MB locally | ≤ 2 s | (D21) (PT-5) (D80) |

Format-specific engines and progressive eligibility are specified in
[FORMATS.md](FORMATS.md).
