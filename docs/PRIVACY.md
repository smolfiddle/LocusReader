# Privacy and Data Retention

The app is fully offline, the manifest declares no `INTERNET` permission, and
it stores no secrets, keys, or tokens. No diagnostics, telemetry, crash reports,
book content, or reading metadata leave the device. The only sensitive Android
permission is `MANAGE_EXTERNAL_STORAGE` (All files access), used solely to list
and read books from local storage without copying them; it is optional and the
app falls back to read-only SAF folder grants when it is off. (D27) (D31)
(D44) (D316) (NG-8) (AC-49) (AC-50) (AC-617) (AC-618)

## What is stored

- `library.db` (app internal data dir) is permanent and metadata-only: book
  identity, last URI, legacy `folder_grant`, provider fields, format, title,
  size, mtime, progress, locator, last-opened time, bookmarks, highlights,
  notes, and the `pinned_grants` table holding multiple SAF tree grants. Direct
  local-storage rows store an internal `file:` handle as `last_uri`, `authority`
  as `local`, and null `provider_root`; cover bytes are never stored in any
  table or column. (D3) (D7) (D67) (D90) (D178) (D222) (D316) (AC-51)
  (AC-193) (AC-301) (AC-673) (AC-674) (AC-675)
- `pinned_grants` resides inside `library.db` and is excluded from Android Auto
  Backup. v1.4 adds the metadata-only `pinned_folders` table in `library.db`
  version 4 storing uri, label, kind, nullable tree_grant, and created_at;
  `pinned_grants` remains the internal SAF permission store. Pinned folder rows
  are omitted entirely from exported metadata JSON, and unpinning a SAF root
  revokes its persistable read permission and cascade-removes child shortcut
  pins. `library.db` version 5 adds no new table and only deduplicates
  directory recent rows with a deterministic folder session key. (D334)
  (D345) (D346) (D347) (D392) (AC-193) (AC-897)
- Backup rules exclude all `database`, `sharedpref`, and `file` domains
  from both `cloud-backup` and `device-transfer`, covering `library.db`,
  `session.db`, WebView directories, the diagnostic log, and any metadata
  export, so reading history and pins stay on device. (D28) (D178) (D222)
  (AC-52) (AC-194) (AC-304) (AC-305)
- Only `FLAG_GRANT_READ_URI_PERMISSION` is persisted for a pinned tree after
  `takePersistableUriPermission` succeeds. Pinning an externally supplied tree
  requires explicit user confirmation, incoming directory `VIEW` URIs must be
  `content://` with verified read permission and masked or rejected
  write-capable flags, persistable single-document `VIEW` read grants are
  persisted so Recently read can reopen them, and unpin or close revokes
  non-persisted transient grants while revoked pins are pruned on startup,
  Picker/Recents load, and `PERMISSION_DENIED`. Clearing recent books releases
  persisted read-only single-document URI permissions that are not pinned
  folder grants. (D179) (D204) (D222) (D358) (D386)
  (AC-197) (AC-198) (AC-199) (AC-200) (AC-201) (AC-296) (AC-297) (AC-298)
  (AC-299) (AC-303)
- `session.db` (`cacheDir`) holds chunked bytes of the currently open book for
  non-seekable sources only. (D3) (D6) (AC-4) The no-copy guarantee means no
  new file containing book bytes is created outside `session.db`, and no code
  path writes book bytes to disk for cover art, thumbnails, zoom tiles, or
  continuous EPUB spine HTML. App preferences and SQLite sidecar files are
  permitted. (D2) (D55) (D176) (D183) (D188) (D213) (D222) (AC-1) (AC-2)
  (AC-3) (AC-207) (AC-217) (AC-238)
- Recently read rows show a small left cover thumbnail decoded on demand in
  memory from bounded book cover bytes over an `"r"`-only PFD and
  `SeekableSource`, with a 2048 px longest-side ceiling, a 384 px bounded inline
  decode target, a 5000 ms Flutter envelope, a retry up to two attempts on
  transient failure, and a skip on final failure. Thumbnails bypass Flutter
  `ImageCache`, are excluded from TalkBack semantics as decorative, and no
  cover bytes are written to `session.db`, any `library.db` column, or any
  image cache or file. (D176) (D180) (D193) (D199) (D201) (D207) (D222) (D358)
  (AC-205) (AC-206) (AC-207) (AC-208) (AC-209) (AC-210) (AC-211) (AC-212)
  (AC-330) (AC-374) (D375)
- Reading recent rows show title, format, progress, and a cover thumbnail for
  grantable rows only. Absolute filesystem paths are never displayed in the UI,
  error copy, diagnostic log, or exported metadata JSON; direct-storage handles
  stay internal and are never handed to another app. SAF added folders keep
  read-only tree rules. (D30) (D175) (D181) (D204) (D222) (D316) (AC-66)
  (AC-113) (AC-114) (AC-204) (AC-213) (AC-307) (AC-308) (AC-603) (AC-604)
  (AC-654) (AC-655) (AC-656)
- Theme, global accent, reading mode, serif text size, line spacing, text
  side padding, file-picker view/sort preferences, and the Recently read switch
  are UI settings only. They hold no book bytes, file paths, or reading
  history, and are never transmitted. Folder navigation state stays in memory
  for the app session only and resets on relaunch. (D100) (D147) (D162) (D366)
  (D365) (D381) (D382) (D383)

## Storage access and the file manager

- All files access is optional. When granted, the in-app file manager lists
  Internal storage and mounted removable volumes from `StorageManager` and reads
  chosen files through `"r"`-only `ParcelFileDescriptor`s. When off, Locations
  lists only added SAF folders and offers `Allow file access` to open the
  Android settings screen plus `Add folder` for the system tree picker. (D316)
  (AC-582) (AC-586) (AC-587) (AC-652) (AC-653)
- The file manager only navigates and picks. It has no rename, copy, move,
  delete, share, or create-folder action, sorts folders first in natural order,
  hides dotfiles, and opens image folders through read-only descriptors with no
  copy. (D317) (AC-591) (AC-592) (AC-593) (AC-594) (AC-657) (AC-658)
- Direct-storage opens, cover decode, and image folders never copy book bytes
  outside memory or `session.db`; a revoked All files access grant reports
  `GRANT_MISSING` with Re-pick recovery. (D316) (AC-601) (AC-602) (AC-616)
  (AC-658)

## WebView storage and diagnostic log

- The EPUB WebView keeps `LOAD_NO_CACHE`, `allowFileAccess=false`,
  `allowContentAccess=false`, and `blockNetworkLoads=true`, with JavaScript
  enabled solely for the narrow trusted-origin bridge. All intercepted
  responses carry `Cache-Control: no-store`, WebView HTTP, code, and DOM caches
  are disabled, and WebView-created cache directories are deleted on session
  close. (D171) (D183) (D217) (D222) (AC-219) (AC-220) (AC-221) (AC-222)
  (AC-276) (AC-277) (AC-278) (AC-279) (AC-280) (AC-281)
- The EPUB document `<base href>` resolves book stylesheets only through the
  virtual `https://locus.invalid/` host; network loads remain blocked and WebView
  caches are deleted on close. Native scroll and link events cross the per-view
  channel on the Android main thread after the trust check. (D171) (D183)
  (D217) (D318) (AC-219) (AC-622) (AC-683)
- The local-only diagnostic log is a bounded in-memory ring buffer that records
  fixed error codes and bounded numeric or category fields only, never raw
  `content://` URIs, file paths, display names, archive entry paths, or
  book-derived exception text. It has no network transmission. (D44) (D222)
  (AC-55) (AC-74) (AC-306) (AC-307) (AC-308) (AC-309) (AC-310)

## Session byte deletion

`session.db` is removed by three independent triggers: explicit delete on book
close (Back), a stale `session_*.db` sweep on app start after a crash or kill,
and `onTrimMemory` restricted to closed or stale sessions. An active Tier 3
session is never trimmed and is bounded by the configured cache cap specified
in [FORMATS.md#cap-limits](FORMATS.md#cap-limits). WebView-created cache
directories are deleted on session close and transient URI grants are revoked
on close. (D11) (D66) (D179) (D217) (AC-5) (AC-6) (AC-7) (AC-8) (AC-281)
(AC-299)

## User controls

Inside Settings "clear recent books": export recent metadata as JSON and clear
recent books (`library.db` rows). The export omits `pinned_folders` entirely
and redacts direct-storage book paths. (D9) (D29) (D70) (D316) (D347) (AC-54)
Inside "about / privacy" the area is revised into About, Privacy, and
Diagnostics subsections: About shows the app name, versionName, versionCode,
Apache-2.0 license, and UnRAR/third-party notices; Privacy states offline
operation, no INTERNET permission, no telemetry, no book copies, optional All
files access with SAF fallback, metadata-only `library.db`, in-memory covers,
and read-only in-place opens; Diagnostics offers the local-only diagnostic log
viewer with no network transmission. (D336) (AC-55) (AC-74) (D44) (D70)
(D222) (D306) Pinned folders are listed once under `Pinned folders` in the
file manager Locations view and once in Settings area 1 using their real
folder names, with per-kind unpin behavior: unpinning a SAF root revokes its
persistable read grant and cascades child pins, while unpinning a direct folder
or SAF child removes only the shortcut. `pinned_grants` is an internal
permission store and is not rendered as a second list. Settings also shows All
files access status with `Manage file access`, retaining `Grant folder access`
as the SAF fallback. The former Picker/Recents top row is removed. (D178)
(D179) (D204) (D222) (D316) (D317) (D334) (D345) (D346) (AC-372) (AC-373)
(AC-605) (AC-606) (AC-607) (AC-677)

Metadata export and clear controls never delete the source document. Moving or
renaming a source leaves its metadata intact until the user clears it, and
"Re-pick file" obtains a one-off read grant and re-links by content hash
without `ACTION_OPEN_DOCUMENT`. (D21) (D29) (D34) (D219) (D222) (AC-91)
(AC-123) (AC-293)

There is no cloud sync of book content and no DRM decryption. AZW3 is out of
scope and reports unsupported format without attempting decryption. (D10)
(D197) (NG-4) (NG-5) (AC-261) (AC-262)

Third-party component licenses are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). (D47) (D62)
