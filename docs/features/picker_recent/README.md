# Feature: picker_recent

Surface: Picker/Recents, the launcher entry point with a gear navigation to
Settings. Pinned folders appear as a compact horizontally scrollable top row
and Settings remains at six areas. (D8) (D36) (D178) (D198) (D204) (D222)
(AC-192) (AC-370) (AC-373)

## Contract

- The primary file entry opens one in-app SAF file browser as the sole internal
  entry for both single books and image folders, in place inside the
  Picker/Recents body with explicit back behavior. It supersedes
  `ACTION_OPEN_DOCUMENT` (D8/D36) and the v1.0 "Open image folder" control
  (D64). Its initial root comes from `ACTION_OPEN_DOCUMENT_TREE` or a pinned
  grant, it enumerates only pinned or granted tree subtrees through
  `DocumentsContract` children, it builds child URIs with
  `DocumentsContract.buildDocumentUriUsingTree`, it verifies read permission
  per child, it never uses `file://`, it never resolves file paths, and it
  never copies chosen bytes. (D175) (D176) (D203) (D205) (D219) (D222)
  (AC-182) (AC-183) (AC-184) (AC-202) (AC-203) (AC-204) (AC-290) (AC-291)
  (AC-337) (AC-338)
- Browser chrome uses Platinum inset wells, 1px bevels, a pinstripe header, a
  header height of at least 56dp, a 24dp header inset, and shared
  `LocusChromeMetrics` spacing. Enumeration projects `COLUMN_DOCUMENT_ID`,
  `COLUMN_DISPLAY_NAME`, `COLUMN_MIME_TYPE`, `COLUMN_SIZE`, and
  `COLUMN_LAST_MODIFIED`, classifies children with `FormatDetector` and
  `library.enabledFormats`, and treats a directory as an image folder when it
  contains at least one image child. Supported formats are listed, while
  disabled P0 formats appear dimmed with token-defined AA-safe shades,
  `enabled: false` semantics, and copy naming Settings → Format handlers.
  (D160) (D203) (D205) (D221) (D222) (AC-185) (AC-186) (AC-187) (AC-188)
  (AC-189) (AC-190) (AC-191) (AC-339) (AC-340) (AC-341) (AC-342) (AC-343)
  (AC-344) (AC-347) (AC-348) (AC-375) (AC-376) (AC-377)
- Multiple read-only pinned tree grants reside in the metadata-only
  `pinned_grants` table inside `library.db`, excluded from Auto Backup, and
  migrated transactionally from legacy `folder_grant` in the v2→v3 migration
  with `books.folder_grant` frozen as read-only legacy. Only
  `FLAG_GRANT_READ_URI_PERMISSION` is persisted after
  `takePersistableUriPermission` succeeds. Revoked pins are pruned on startup,
  Picker/Recents load, and `PERMISSION_DENIED`. An unpin action is exposed on
  pinned folders and revokes transient grants. (D178) (D179) (D204) (D222)
  (AC-193) (AC-194) (AC-199) (AC-200) (AC-201) (AC-298) (AC-300) (AC-301)
  (AC-302) (AC-303) (AC-370) (AC-371) (AC-372)
- A narrow directory `VIEW` intent-filter claims only
  `vnd.android.document/directory` and tree URIs so external file managers
  such as Material Files offer Locus in Open With for folders. Incoming
  directory `VIEW` URIs must be `content://` with verified read permission,
  write-capable transient grant flags are masked or rejected, and pinning an
  externally supplied tree requires explicit user confirmation. (D179) (D206)
  (D222) (AC-195) (AC-196) (AC-197) (AC-198) (AC-296) (AC-297)
- `recents()` supplies rows showing title, format, progress, and a small left
  in-memory cover thumbnail for grantable rows. File paths are never
  displayed. Cover decode is on demand from bounded book cover bytes over an
  `"r"`-only PFD and `SeekableSource` through bounded `ImageDecoder` with a
  2048 px longest-side ceiling and a 250 ms deadline, bypasses Flutter
  `ImageCache`, skips on failure, and writes no cover bytes to `session.db`,
  any `library.db` column, or any file. A row whose URI is not grantable shows
  no cover and offers Re-pick file. (D30) (D176) (D180) (D181) (D193) (D201)
  (D207) (D222) (AC-66) (AC-113) (AC-114) (AC-205) (AC-206) (AC-207)
  (AC-208) (AC-209) (AC-210) (AC-211) (AC-212) (AC-213) (AC-214) (AC-330)
- Row tap opens a grantable `last_uri` via `open(uri)`. Reopen precedence is
  grantability (`GRANT_MISSING`), then MIME or extension, then stored
  `books.format`, then read-only magic sniffing, then disabled-format or DRM
  refusal, then `UNSUPPORTED_FORMAT`. External single-document `VIEW` intents
  and Re-pick obtain one-off read grants without reintroducing
  `ACTION_OPEN_DOCUMENT`. (D191) (D219) (D222) (AC-244) (AC-292) (AC-293)
  (AC-294) (AC-295)
- Incomplete rows (`id == null`) offer "Re-pick file"/resume regardless of
  `last_uri` grantability. (D88) (AC-116) An ungrantable `last_uri` retains
  metadata and offers "Re-pick file" → `repick(sessionUuid, newUri)`: match by
  `id`, else confirmed `authority + display_name` with `size`/`mtime`
  corroboration. With no confident match, start a fresh row and leave the old
  row untouched. (D34) (D90) (D88) (AC-91) (AC-123)

## States

- Empty: no recents → "Pick a file" action opening the in-app SAF browser and
  the file-manager hint explaining the `VIEW` intent flow. The browser empty
  state names its recovery action and emits a live-region announcement.
  (D36) (D42) (D175) (D222) (AC-62) (AC-112) (AC-350) (AC-352) (AC-353)
- Loading: recents query, browser subtree enumeration, and source open/hash
  backfill in flight. Controls remain responsive with progress indication and
  a live-region announcement. (D44) (D57) (D222) (AC-349) (AC-353)
- Error: unsupported, disabled, or DRM-protected file → unsupported-format
  error, with AZW3 reporting unsupported format and attempting no decryption.
  An ungrantable URI offers "Re-pick file" recovery. A revoked pin is pruned.
  Failures are recorded in the redacted in-memory diagnostic ring buffer.
  Copy names the recovery action, not user blame. (D17) (D34) (D44) (D58)
  (D179) (D197) (D222) (DC-10) (AC-261) (AC-262) (AC-303) (AC-306)
  (AC-307) (AC-308) (AC-309) (AC-310) (AC-351) (AC-352)

Accessibility: TalkBack labels and named pinned-row labels, ≥48dp touch
targets, dynamic type at 2x and 3x, AA text and non-text contrast, decorative
cover thumbnails excluded from TalkBack semantics, and loading, empty, and
error live-region announcements on browser, row, pinned, and settings
controls. (D42) (D160) (D199) (D221) (D222) (AC-345) (AC-346) (AC-347)
(AC-348) (AC-353) (AC-371) (AC-374) (AC-378)
