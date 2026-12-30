# Architecture

Locus Reader is a Flutter 3.41 Android application (min API 30) with a Kotlin
platform layer bridging Android document providers, SQLite, and native render
engines. (D15) (D16) (D54)

```
VIEW intent / in-app file manager (direct storage + SAF added folders) /
ACTION_OPEN_DOCUMENT_TREE / launcher
        │
        ▼
Flutter UI (lib/) — features: picker_recent, reader, settings, first_run
        │  LocusBridge over MethodChannel("locus/bridge")
        ▼
Kotlin platform layer (android/app/src/main/kotlin/dev/smolfiddle/locusreader/)
  source/  DirectSource │ PersistentSource │ ChunkResolver
  session/ ChunkWriter │ SessionDb │ CleanupSweep
  render/  EpubRenderer │ PdfiumBridge │ ArchiveRenderer
  meta/    LibraryDb (SQLite + versioned migrations)
        │
        ├─ SeekableSource (read/size) → "r"-only PFD / tree child
        ├─ file: direct handles → read-only File PFDs (Tier 1, D316)
        ├─ DocumentsContract → granted tree enumeration (added folders)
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
never branch on tier. (D4) (D73) (AC-69) Content-provider descriptors are obtained with
`ContentResolver.openFileDescriptor(uri, "r")`; direct local-storage books use
`ParcelFileDescriptor.open(file, MODE_READ_ONLY)` through the same Tier 1
source contract. No path passes `"w"`, `"rw"`, `"wt"`, or `"rwd"`. (D32)
(D316) (D86) (AC-12) (AC-89) (AC-92) (AC-601)

| Tier | Selection condition | Implementation | Seekability probe |
|---|---|---|---|
| 1 — Direct | Seekable content descriptor without tree grant, or direct `file:` file handle | `DirectSource` over the PFD | `Os.lseek(fd, 0, SEEK_CUR)` (D4) (D316) (AC-93) (AC-653) |
| 2 — Persistent | Seekable child under a persistent tree grant | `PersistentSource` resolving the child PFD | `Os.lseek` on each child PFD (D61) (D73) (AC-88) |
| 3 — Chunked | Non-seekable stream | `ChunkResolver` over `session.db` | Sequential stream only (D5) (D78) |

There is no fourth tier: ranged-provider and HTTP-range fetching are excluded.
(D78) Tree-grant enumeration for image folders is a `DocumentsContract` service,
not a `SeekableSource`. (D61) Direct image folders use read-only descriptors
over `File` children under the same no-copy rule. (D316)

## In-app file manager (v1.3)

Picker/Recents has one primary `Browse files` action (TalkBack `Browse files and
folders`) that opens an in-place file manager inside the Picker/Recents body;
there is no fifth surface. (D317) (AC-577) (AC-578) (AC-581)

- **Locations** is the root view. With All Files Access granted on Android 11+,
  it lists Internal storage and mounted removable volumes from
  `StorageManager`. It lists pinned folders under `Pinned folders` from the metadata-only `pinned_folders` table, with real names resolved from `File.name` or SAF `DISPLAY_NAME`. Any folder can be pinned or unpinned from its row; unpinning a SAF root revokes the read grant and cascade-removes child shortcut pins, while direct and child pins remove only the shortcut. `pinned_grants` remains the internal permission store. (D334) (D343) (D345) (D346)
  `Add folder` opens `ACTION_OPEN_DOCUMENT_TREE`, persists read-only permission,
  and enters the selected folder. Without All Files Access, `Allow file access`
  opens the Android all-files-access screen and the view refreshes on resume.
  (D316) (D317) (AC-582) (AC-584) (AC-585) (AC-586) (AC-587) (AC-588)
- **Folder view** shows a horizontally scrollable tappable breadcrumb, compact
  Platinum inset-well rows sorted folders-first in case-insensitive natural
  order, dotfile omission, and no rename, copy, move, delete, share, or
  create-folder actions. Rows show an icon, name, and meta; disabled P0 formats
  are dimmed with `Settings → Format handlers` semantics. A folder with at
  least one image child offers `Open as image folder`. (D317) (AC-589)
  (AC-590) (AC-591) (AC-592) (AC-593) (AC-594) (AC-595) (AC-597) (AC-598)
  (AC-599)
- **Direct storage** uses `file:` handles internally only. `browserLocations`,
  `browserChildren`, `open` (`formatHint: image_folder`), and `cover` are frozen
  in [V13-INTERFACES.md](V13-INTERFACES.md). Absolute paths are never displayed,
  logged, or exported; `exportMetadata` redacts direct paths. Direct rows store
  `authority = local`, null `provider_root`, and relink by content hash on
  Re-pick. (D316) (AC-603) (AC-604) (AC-655) (AC-656) (AC-673) (AC-674)
  (AC-675)
- **SAF added folders** keep the v1.1 pinned-grants table and read-only tree
  rules. Child enumeration now lists children of
  `DocumentsContract.getDocumentId(uri)` so subfolder navigation descends
  correctly, and external directory `VIEW` intents still enter the browser.
  (D219) (D317) (AC-608)

## EPUB scroll reliability (v1.3)

`EpubPlatformView` dispatches the frozen six-event set (`scroll`, `centerTap`,
`spineEnd`, `pageFinished`, `chapterLink`, `internalLink`) on the Android main
thread before `MethodChannel.invokeMethod`, because JavaBridge callbacks arrive
off the main thread. The sanitized document `<base href>` ends with a slash so
relative `<link rel="stylesheet">` URLs resolve through `VirtualAssetResolver`,
theme and typography JS guard a missing document root and reapply on page
finish, and the script does not emit an initial zero-fraction scroll report that
could overwrite a restored fine CFI. Asset and external-link failures stay local
`LogBuffer` codes. (D318) (AC-619) (AC-620) (AC-621) (AC-622) (AC-624) (AC-625)
(AC-680)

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
First-run banner. (D8) (D41) (AC-70) The file manager is an in-place
Picker/Recents body, not a fifth surface. (D317) Table of contents and reader
display controls appear as sheets, not surfaces. (D41) (AC-71) Surface
contracts and states live in `docs/features/`:
[picker_recent](features/picker_recent/README.md),
[reader](features/reader/README.md),
[settings](features/settings/README.md),
[first_run](features/first_run/README.md).

## Reading modes (v1.4)

Reader has two global modes, Horizontal and Vertical, selectable for every format
from the Reader toolbar and Reader settings sheet, persisted in `library.db`,
and defaulting to Vertical on first launch; legacy stored values `tap` and
`scrollSwipe` map to Horizontal and Vertical. (D323) (D344) (D355)

- **Horizontal mode:** full-page fit; edge taps and horizontal swipes turn pages
  instantly; vertical drag does not turn pages; tap detection suppresses taps
  after movement beyond touch slop; EPUB advances one screenful instantly;
  image-bearing formats prefetch a bounded three-entry in-memory
  previous/current/next cache and swap cached pages without awaiting the bridge.
  (D323) (D325) (D340) (D355) (D356)
- **Vertical mode:** continuous vertical list fitted to viewport width with lazy
  append; vertical drag follows the finger naturally (drag down moves back and
  drag up moves forward); horizontal swipe turns the next or previous page or
  one screenful instantly; EPUB keeps continuous chapter scroll with horizontal
  swipe one screenful; left/right edge taps are disabled while center tap still
  toggles the toolbar. (D323) (D324) (D341) (D355) (D356)
- **No slide animation:** all horizontal page slides, drag-follow transforms,
  snap animations, and smooth screenful animations are removed; vertical
  scrolling and 120–180 ms fades remain. (D356)
- **Text top spacing:** text pages, continuous text lists, and native Android
  EPUB reserve the top system inset plus 16dp while image formats remain
  full-bleed; bottom padding remains gesture inset plus 16dp. (D384)
- **Unified mode selector:** the toolbar mode button shows the current mode and
  opens a Reading mode sheet using the same `ReaderModeSelector` square bevel
  segments, icons, labels, and checked state as Reader settings. (D367)
- **Image page loading:** Horizontal-mode image formats use the active reading
  theme's page token, while Vertical-mode continuous image loading uses one
  in-flight priority request queue with a two-page preload window, protected
  visible entries, stale-response discard, and no tight retry loop. (D369)
  (D393)
- **Toolbar and bottom scrubber:** the 120dp Reader toolbar keeps back, title,
  reading mode, reading theme, and Reader settings in its top row and restored
  Table of contents, Bookmark, and Highlight and note controls in its second
  row; the interactive framed progress scrubber lives in a slim bottom strip
  shown only while the toolbar is visible with a percentage badge, and no
  transient bottom loading bar is shown during page loads. (D357) (D368)
  (D373)
- **Typography and side padding:** Reader settings edits serif text size (10 to
  48), line spacing (1.0 to 2.4), and text side padding (16 to 48, default 24dp)
  live with steppers and numeric entry; values persist globally through
  appearance bridge methods and apply to EPUB, TXT, HTML, and Markdown while
  images stay full-bleed. (D366)
- **EPUB touch:** the platform WebView receives single-finger vertical drags
  with an eager gesture recognizer, chooses `touch-action` per mode, and keeps
  the six-event main-thread bridge; cover pages do not trap drag scroll and
  scroll progress is flushed on pause and close. (D326) (D344) (D359)
- **Position restore:** close, system back, and app pause/inactive/detach flush
  pending fine-CFI and page progress before session close; paged formats restore
  the saved page, EPUB restores the fine CFI scroll, and continuous vertical
  lists store an `@fraction` locator suffix that restores page plus within-page
  offset. (D359)
- **Picker state and pinned folders:** Picker/Recents stays mounted offstage
  across Reader and Settings so closing a book returns to the exact folder or
  pinned folder view for the session, while relaunch starts at home; pinned
  folders have their own full-width home button bar and list, with no pinned
  section in Locations and Settings management retained, and home shows a
  full-width Clear recent books action below recents with the Settings confirm
  bar. Folder views provide persisted List/Grid views with Name, Type, Size,
  and Last Modified sorting, direction, and Folder First, and Recently read can
  be disabled in Settings area 5 to hide the home list and stop new entries
  while preserving history. (D364) (D365) (D372) (D381) (D382)
- **Launcher identity:** the finalized Platinum logo, a beveled platinum L with
  navy pinstripe edge inlay and ice-blue dot on transparency, is bundled at
  `assets/logo.png` and replaces the Android launcher icon at mdpi through
  xxxhdpi. (D374)
- **Recents reliability:** close awaits platform session close before Picker
  rebuilds; persistable single-document VIEW read grants are persisted and
  non-persisted transient grants are revoked on close; recents rows expose an
  `accessible` flag, inaccessible rows show a visible Re-pick file button and
  skip cover decode, archive and EPUB cover decoders run inline on the plugin
  worker with a 384 px bounded target under the 2048 px ceiling, the Flutter
  cover envelope is 5000 ms, transient cover failures retry up to two attempts,
  and cover archive cache entries close after each read. (D358) (D375)
- **Full-bleed content:** Reader content has no permanent 24dp inset or reserved toolbar strip; images use full-viewport contain fit, text uses adaptive edge padding up to 16dp, and the toolbar overlays content. (D329)
- **Bounded page transport:** GET_PAGE returns text and HTML payloads unchanged, Base64-bounds only image pages through a bounded render loop that honors sub-1 scale ceilings and the PDF 1.5x default scale, serializes active EPUB document reads, and maps oversized pages to Reload rather than Re-pick. Transient VIEW grants stay per session, Grid tiles open across the full tile area, external directory back refreshes Locations, and plugin dispose is idempotent. (D389)

## Visual tokens and appearance state (D100–D159)

`lib/core/theme.dart` resolves every color from a `ReadingTheme` (`dark`,
`light`, `sepia`) and one global `LocusAccent` (`ice`, `slateBlue`,
`mutedLavender`, `warmBronze`) via `resolveLocusTokens`, returning `LocusTokens`
for chrome, page, header gradient, on-surface text, accent shades, bevels,
separation border, and progress track. `buildLocusTheme` derives `ThemeData`
from those tokens; system night-mode changes never alter the selected theme.
(D100) (D146) (D159) (AC-125) (AC-172)

Launch default is Light retro Platinum with the ice swatch; stored Dark, Light, and Sepia choices persist and system-follow is retired. (D100) (D383)
(D130) (D146) Themes switch from the Reader toolbar and Settings → Reading
theme, and one global accent preference applies to all three themes. (D102)
(D147) (AC-126) (AC-127) (AC-128) (AC-162)

| Theme | Chrome | Page | Header | Outline / separation |
|---|---|---|---|---|
| Dark | `#121212` charcoal | `#161514` warm charcoal | `#0A246A`→`#153A63` blue pinstripe gradient | `#6E8291` (4.70:1 on chrome, 4.57:1 on page) |
| Light | `#E6E9ED` Platinum silver/white | `#F5F7FA` | `#0A246A`→`#1F5E9C` navy gradient | `#6B7B8A` outline, `#5B6876` separation |
| Sepia | `#E8D9BE` parchment | `#F3E7D1` | `#D9C3A0` bronze-bevel parchment | `#8A5A2B` bronze bevel |

(D104) (D123) (D124) (D132) (D137) (D138) (D143) (D149) (D150) (D155)
(D328) (D351) (AC-129) (AC-130) (AC-131) (AC-156) (AC-157) (AC-158)
(AC-173)

Progress track is `#4E667A` in dark, chrome text `#E6EDF2`, and page text
`#ECEAE4`. Confirm fills are `#2E7D32` with white icon and cancel fills are
`#B3261E` with white icon. (D328) (D333)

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
and the first-run banner only; empty-state bokeh is removed under D330. The
pinstriped reader toolbar and grouped Settings section headers remain, with
serif headings, humanist sans controls, adjustable serif reading content,
custom 2-tone glossy skeuomorphic icons with 1px outline, 48dp square bevel
icon buttons, square bevel Format handler switches with visible ON/OFF, three
square bevel Reading theme tiles, beveled radios for Session cache cap,
full-width stacked Settings actions, two-segment red X / green check confirm
bars, inset recents wells with format badge, framed progress bar plus
percentage, quiet 120–180 ms fades with pressed-bevel inversion, no spring
physics, and no tap sounds. (D331) (D332) (D333) (D348) (DC-14) (DC-15)
(DC-16) (DC-17) (DC-18) (DC-24)

`LocusController` owns `_readingTheme`, `_accent`, and `_readingMode`, exposes
tokens and mode, and persists all through `LocusAppearanceStore` on the single
`locus/bridge` channel (`readingTheme`/`setReadingTheme`,
`accent`/`setAccent`, `readingMode`/`setReadingMode`), backed by `library.db`
settings; absent stored preferences fall back to Light and ice, with
reading mode defaulting to Vertical. Browser view/sort preferences and the
Recently read switch persist through `browserPreferences` and
`recentsEnabled`. (D323) (D328) (D344) (D100) (D147) (D162) (D95) (D381)
(D382) (D383)

## MethodChannel contract

`lib/core/contracts.dart` defines the frozen `LocusBridge` interface used by all
features; no feature calls `MethodChannel` directly. (D15) The channel name is
`locus/bridge`. Errors arrive as `PlatformException` and are mapped to
`LocusBridgeException(code, message)` with action-oriented copy. (DC-10) (D34)

| Method | Arguments | Result |
|---|---|---|
| v1.4 methods | `readingMode`, `setReadingMode`, `pinnedFolders`, `pinFolder`, `unpinFolder`, `appVersion`, EPUB view `setReadingMode` | Frozen exact schemas, errors, and threading in [V14-INTERFACES.md](V14-INTERFACES.md); `pinned_folders` v4 table is metadata only and omitted from export. (D322) (D344) |
| v1.5 methods | `browserPreferences`, `setBrowserPreferences`, `recentsEnabled`, `setRecentsEnabled` | Frozen schemas in [V15-INTERFACES.md](V15-INTERFACES.md); preferences are metadata-only settings and BrowserEntry adds optional `mtime`. (D381) (D382) |
| `open` | `uri`, `treeGrant?`, `formatHint?` | `sessionId`, `sessionUuid`, `tier`, `format`, `title`, `pageCount`, `progress`, `locator`, `notice?`, `error?` |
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
| `readingTheme` / `setReadingTheme` | `value` on set | `value` (`dark`\|`light`\|`sepia`, default `light`) / `ok` |
| `browserPreferences` / `setBrowserPreferences` | preference map | `{viewMode, sortField, sortAscending, folderFirst}` / `ok` (D381) |
| `recentsEnabled` / `setRecentsEnabled` | `enabled` on set | `{enabled}` / `ok` (D382) |
| `accent` / `setAccent` | `value` on set | `value` (`ice`\|`slateBlue`\|`mutedLavender`\|`warmBronze`) / `ok` |
| `browserRoots` / `browserChildren` | `uri` for children | pinned grants list / `{children: [BrowserEntry]}` (v1.3 envelope) |
| `browserLocations` | — | `{locations: [{kind, uri, label, removable}]}` (D316) |
| `storageAccessStatus` | — | `{supported, granted}` (D316) |
| `requestStorageAccess` | — | `{requested}` (D316) |
| `pinTree` / `unpinTree` | `uri` | `{pinned}` |
| `cover` | `uri`, `format?` | in-memory cover payload; accepts direct handles (D316) |
| `pageAtScale` | `sessionId`, `pageIndex`, `scale` | zoom re-render payload |
| `epubAppend` / `epubJumpCfi` | `viewId`, payload | `{ok}` on `locus/epubView/<id>` |
| `getBookmarks` | `sessionId` | `bookmarks: [{locator, label, createdAt}]` |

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

Full v1.3 channel schemas, including the `{children}` envelope, direct
`formatHint` value `image_folder`, all four required `browserLocations` keys,
and the six-event `epubEvent` set, are frozen in [V13-INTERFACES.md](V13-INTERFACES.md).
(D316) (D317) (D318)
