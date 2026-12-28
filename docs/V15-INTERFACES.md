# v1.5 Additive Picker and Recently Read Interfaces (D381-D388)

Frozen normative schema mirror of `spec/spec.md` §3.17.49 and §3.17.50. Existing v1.1 through v1.4 rows remain active.

| Channel / surface | Method or payload | Contract | Decision |
|---|---|---|---|
| `MethodChannel("locus/bridge")` | `browserPreferences` | No args. Returns `{viewMode: "list"|"grid", sortField: "name"|"type"|"size"|"lastModified", sortAscending: bool, folderFirst: bool}`. Missing or invalid stored values fall back to `list`, `name`, `true`, `true`. Runs on the platform worker. | (D381) |
| `MethodChannel("locus/bridge")` | `setBrowserPreferences` | Args `{viewMode, sortField, sortAscending, folderFirst}` with validated enum strings and booleans. Persists settings `browser_view_mode`, `browser_sort_field`, `browser_sort_ascending`, and `browser_folders_first` in `library.db`. Returns `{ok: true}`. Invalid values fail with `BAD_ARGUMENT`. Runs on the platform worker. | (D381) |
| `MethodChannel("locus/bridge")` | `recentsEnabled` | No args. Returns `{enabled: bool}` from `recents_enabled` setting, default `true`. Runs on the platform worker. | (D382) |
| `MethodChannel("locus/bridge")` | `setRecentsEnabled` | Args `{enabled: bool}`. Persists `recents_enabled` in `library.db` settings. Returns `{ok: true}`. Invalid values fail with `BAD_ARGUMENT`. Runs on the platform worker. | (D382) |
| `MethodChannel("locus/bridge")` | `browserChildren` child entry | Adds optional integer `mtime` (epoch milliseconds) from SAF `COLUMN_LAST_MODIFIED` or direct `File.lastModified()`. Existing fields are unchanged and absent values are allowed. | (D381) |

## Defaults and privacy

Defaults are List view, Name ascending, Folder First on, and Recently read enabled. Preferences are metadata-only UI settings stored in `library.db` settings and omitted from book content paths. Clearing recent books releases persisted read-only single-document URI permissions that are not pinned folder grants. `"r"`-only descriptors, `SeekableSource`-only parsers, metadata-only `library.db`, and no `INTERNET` permission remain unchanged.
