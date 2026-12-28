# Feature: picker_recent

Surface: Picker/Recents, the launcher entry point with a gear navigation to
Settings. It contains one primary `Browse files` action, an in-place Platinum
file manager, and the Recently read list. (D8) (D36) (D316) (D317) (AC-577)
(AC-578) (AC-581)

## Contract

- Picker/Recents exposes `Browse files` with TalkBack label `Browse files and
  folders` and a second full-width `Pinned folders` button bar with TalkBack
  label `Open pinned folders`; the bar opens the pinned folders list with real
  names and per-row unpin controls. Picker stays mounted offstage across Reader
  and Settings so closing a book returns to the exact folder or pinned folder
  view for the session. Home shows a full-width Clear recent books action when
  Recently read is enabled or recent history exists, using the same confirm bar
  as Settings; confirming clears entries and in-memory covers while cancel
  preserves them, and the action is hidden only when Recently read is disabled
  with no history. (D317) (D364) (D365) (D372) (D382) (AC-579) (AC-580)
  (AC-965) (AC-966) (AC-969) (AC-970) (AC-1003)..(AC-1007) (AC-1033)..(AC-1053)
- The in-app file manager is an in-place Picker/Recents body with explicit back
  behavior and no fifth surface. Its root is the Locations view: Internal
  storage and mounted removable volumes when All Files Access
  (`MANAGE_EXTERNAL_STORAGE`) is granted, plus `Add folder` which opens
  `ACTION_OPEN_DOCUMENT_TREE`, persists read-only permission, and enters the
  selected folder. Pinned folders are reached from the Picker home Pinned
  folders bar, not Locations; without All Files Access, Locations shows `Allow
  file access`. Any folder row exposes a square bevel pin control that toggles
  a metadata-only shortcut; unpinning a SAF root revokes its read grant and
  cascades child pins while direct and child unpins remove only the shortcut.
  Rows use shared 48dp square bevel pin and next-arrow buttons. (D316) (D317)
  (D331) (D334) (D343) (D345) (D346) (D364) (AC-582)..(AC-588)
  (AC-644)..(AC-646) (AC-967)
- Folder views show a horizontally scrollable tappable breadcrumb trail. Back
  moves to the parent folder, back at a location root returns to Locations, and
  back at a pinned folder root returns to the pinned folders list; closing a
  book returns to the exact folder or pinned folder view that opened it for the
  session. (D364) (D365)
  Folder views offer List and Grid modes plus a Sort and view sheet with sort
  fields Name, Type, Size, and Last Modified, Ascending and Descending
  direction, and Folder First, defaulting to List, Name ascending, and Folder
  First on. Preferences persist in library.db across launches; SAF and direct
  entries carry optional mtime and unknown mtimes sort last. Entries starting
  with `.` are omitted; no rename, copy, move, delete, share, or create-folder
  action exists. List rows and Grid tiles show an icon, name, and meta (`Folder`
  or `Image folder`; format plus human-readable size) with labeled 48dp pin and
  open controls. A folder with at least one image child offers `Open as image
  folder` (semantics `Open <folder> as an image folder`) and opens through
  read-only descriptors with no copy. Pin and unpin are metadata-only
  shortcuts, not file-management mutations; rename, copy, move, delete, share,
  and create-folder remain absent. (D316) (D317) (D334) (D348) (D381)
  (AC-589)..(AC-601) (AC-647)..(AC-658)
- Disabled P0 files use token-defined AA-safe shades with `enabled: false`
  semantics whose label and visible copy name `Settings → Format handlers`.
  Image files inside a folder are informational image rows that point to the
  folder's `Open as image folder` action. (D317) (D205) (D221) (AC-597)
  (AC-598)
- Direct-storage handles are internal `file:` values with `"r"`-only
  `ParcelFileDescriptor` opens through Tier 1 `DirectSource`. Direct rows store
  `authority = local`, null `provider_root`, and are recorded in Recents with
  reopen, cover thumbnail, and Re-pick by content hash. Revoked All Files Access
  reports `GRANT_MISSING`. Absolute filesystem paths are never displayed,
  logged, or exported. (D316) (AC-601)..(AC-604) (AC-615) (AC-616)
  (AC-659)..(AC-661) (AC-673)..(AC-676)
- Pinned SAF folders keep the metadata-only `pinned_grants` permission table and
  `pinned_folders` list table in metadata-only `library.db` v4 (omitted from
  `exportMetadata` JSON), read-only
  `FLAG_GRANT_READ_URI_PERMISSION`, `takePersistableUriPermission` only, revoked
  pin pruning, and narrow directory `VIEW` intent-filter. SAF child enumeration
  reads children of `DocumentsContract.getDocumentId(uri)` so subfolder
  navigation works. (D178) (D179) (D204) (D206) (D219) (D222) (D317)
  (AC-193) (AC-199)..(AC-202) (AC-290) (AC-291) (AC-296)..(AC-303) (AC-608)
  (AC-644)
- `recents()` supplies rows showing title, format, progress, an `accessible`
  boolean, and a small left in-memory cover thumbnail for grantable rows. Close
  awaits platform session close before Picker rebuilds, persistable
  single-document VIEW grants are persisted, non-persisted transient grants
  are revoked on close, and inaccessible rows show a visible Re-pick file
  button and skip cover decode. Cover decode is on demand from bounded book
  cover bytes over an `"r"`-only PFD and `SeekableSource` through bounded
  `ImageDecoder` with a 2048 px longest-side ceiling and 384 px bounded inline
  decode target; the Flutter cover envelope is 5000 ms, transient failures retry
  up to two attempts, archive session cache entries close after each cover read,
  Flutter `ImageCache` is bypassed, failure is skipped, and no cover bytes are
  written to `session.db`, any `library.db` column, or any file. File paths are
  never displayed. (D30) (D176) (D180) (D181) (D193) (D201) (D207) (D222)
  (D358) (D375) (AC-66) (AC-205)..(AC-214) (AC-942)..(AC-947)
- Row tap opens a grantable `last_uri` via `open(uri)`. Reopen precedence is
  grantability (`GRANT_MISSING`), then stored `library.db` format, then
  read-only magic sniffing, then disabled-format or DRM refusal, then
  `UNSUPPORTED_FORMAT`. Re-pick selects through the file manager to relink by
  content hash. (D191) (D219) (D316) (AC-91) (AC-123) (AC-244) (AC-292)..(AC-295)
  (AC-661) (AC-676)

## States

- Empty: no recents shows `Nothing open yet`, `No copies are kept`, and copy
  mentioning an `added folder`, with the single `Browse files` action and no
  bokeh ornament. When Recently read is disabled in Settings, the home heading,
  empty state, and rows are hidden while existing history stays stored. File
  manager empty states name recovery actions and emit live-region
  announcements. (D36) (D317) (D382) (AC-62) (AC-112) (AC-350) (AC-635)..(AC-637)
  (AC-678) (AC-1047)..(AC-1053)
- Loading: recents query, access status check, location load, subtree
  enumeration, and source open/hash backfill in flight. Controls stay responsive
  with a progress indicator and live-region announcement. (D44) (D57) (D317)
  (AC-349) (AC-611)
- Error: unsupported, disabled, or DRM-protected file renders an
  unsupported-format error; ungrantable URI offers Re-pick file; revoked pin is
  pruned; file-manager error copy names the recovery action; failures enter the
  redacted in-memory diagnostic log. (D17) (D34) (D44) (D58) (D179) (D222)
  (AC-261) (AC-262) (AC-303) (AC-306)..(AC-310) (AC-351) (AC-352) (AC-612)
  (AC-655) (AC-679)

Accessibility: TalkBack labels on Locations, breadcrumb, Add folder, Allow file
access, view/sort controls, Sort and view sheet choices, Unpin folder,
image-folder action, and file rows and Grid tiles; ≥48dp touch targets;
AA text and non-text contrast in every theme and accent; 2x/3x dynamic type
adaptation; decorative cover thumbnails excluded from TalkBack semantics; and
loading, empty, and error live-region announcements. (D42) (D160) (D199) (D221)
(D317) (AC-345)..(AC-353) (AC-374) (AC-378) (AC-609) (AC-610) (AC-613) (AC-614)
