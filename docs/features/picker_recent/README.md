# Feature: picker_recent

Surface: Picker/Recents, the launcher entry point with a gear navigation to
Settings. (D8) (D36)

## Contract

- "Pick a file" calls `LocusBridge.pickFile()` → `ACTION_OPEN_DOCUMENT`
  (system DocumentsUI, not a third-party file manager), then `open(uri)`.
  (D36) (AC-61)
- `recents()` supplies rows showing title, format, and progress only; file
  paths are hidden by default. Row tap opens a grantable `last_uri` via
  `open(uri, treeGrant)`. (D30) (AC-65) (AC-66) (AC-113) (AC-114)
- Incomplete rows (`id == null`) offer "Re-pick file"/resume regardless of
  `last_uri` grantability. (D88) (AC-116) An ungrantable `last_uri` retains
  metadata and offers "Re-pick file" → `repick(sessionUuid, newUri)`: match by
  `id`, else confirmed `authority + display_name` with `size`/`mtime`
  corroboration; with no confident match start a fresh row and leave the old
  row untouched. (D34) (D90) (D88) (AC-91) (AC-123)
- When a tree grant exists, "Open image folder" opens the granted directory
  for in-place paginated image reading. (D64) (D45) (AC-60)

## States

- Empty: no recents → "Pick a file" action and the file-manager hint explaining
  the `VIEW` intent flow. (D36) (AC-62) (AC-112)
- Loading: recents query and source open/hash backfill in flight; controls
  remain responsive with progress indication. (D57) (D44)
- Error: unsupported, disabled, or DRM-protected file → unsupported-format
  error; ungrantable URI → "Re-pick file" recovery action; failures are logged
  locally. Copy names the recovery action, not user blame. (D17) (D58) (D10)
  (D34) (D44) (DC-10)

Accessibility: TalkBack labels, ≥48dp touch targets, and dynamic type on file,
row, and settings controls. (D42) (DC-5)
