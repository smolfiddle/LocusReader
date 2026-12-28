# Feature: settings

Surface: reached from Picker/Recents via the gear navigation; contains
exactly six areas and no "import folder" control. The reader toolbar opens a
settings sheet, not this surface. (D9) (D70) (D41) (AC-73) (AC-56) (AC-71)

## Contract

| Area | Bridge action | Decision |
|---|---|---|
| SD card access / folder grants | `storageAccessStatus()` / `requestStorageAccess()` show All files access status and `Manage file access`; `takeTreeGrant()` opens `ACTION_OPEN_DOCUMENT_TREE` for `Grant folder access`; one `Pinned folders` list from `pinnedFolders()` with real names and per-kind `unpinFolder()` | (D64) (D316) (D317) (D334) (D345) (AC-58) (AC-59) (AC-605)..(AC-607) (AC-677) |
| Format handlers | `enabledFormats()` / `setEnabledFormats()` gate in-app `VIEW` handling of claimed MIME types and extensions; each row uses a square bevel switch with visible ON/OFF | (D51) (D58) (D332) (D348) (AC-57) |
| Reading theme | Dark default, Light and Sepia as three equal square bevel tiles, and four AA-safe accent swatches via `readingTheme`/`setReadingTheme` and `accent`/`setAccent` (system day/night ignored) | (D100) (D101) (D102) (D145) (D146) (D147) (D158) (D328) (D332) (D360) (AC-72) (AC-125) (AC-126) (AC-128) (AC-162) |
| Session cache cap | Configurable cap, default 256 MB, using beveled radio marks | (D9) (D35) (D348) |
| Clear recent books | `clearRecents()` and `exportMetadata()` JSON export inside this area (direct paths redacted, pinned_folders omitted), full-width stacked buttons, confirm bar red X cancel and green check confirm; Settings keeps this clear action after Picker home gained its own Clear recent books action | (D29) (D70) (D316) (D333) (D347) (D372) (AC-54) (AC-656) (AC-1007) |
| About / privacy | Three labeled subsections About (app name, versionName/versionCode via `appVersion()`, Apache-2.0, UnRAR/third-party notices), Privacy (offline, no INTERNET, no telemetry, no copies, optional All files access with SAF fallback, metadata-only DB, in-memory covers, read-only in-place), Diagnostics (`logs()` local-only viewer with no transmission) | (D44) (D70) (D336) (D344) (AC-55) |

Area 1 retains the exact title `SD card access / folder grants` and
`Grant folder access`. Its description reads: "Browse books directly with All
files access, or add read-only folders to browse in place without copying."
`Manage file access` opens the Android all-files-access screen for Locus
Reader and the status refreshes on resume. (D316) (D317) (AC-605) (AC-606)
(AC-607)

## States

- Empty: no added folders yet, no enabled overrides, no recent rows to clear,
  or no diagnostic log entries. (D64) (D58) (D29) (D44) (AC-677)
- Loading: storage access status, tree-grant prompt, metadata export, clear
  recents, and log retrieval in flight. (D64) (D316) (D29) (D44)
- Error: grant declined or database write failure rolls back atomically and
  appends a local-only diagnostic entry; error copy names the recovery action.
  (D22) (D44) (D70) (DC-10) (AC-121)

Accessibility: TalkBack labels, ≥48dp touch targets, and dynamic type at 2x and
3x on all six areas and their controls. (D42) (D317) (DC-5) (AC-614)

## v1.4 controls

Settings keeps six areas in the existing order with full-width stacked action buttons, shared 48dp square bevel icon buttons, square bevel Format handler switches, square bevel Reading theme tiles, and 48dp two-segment confirm bars. (D331) (D332) (D333) (D335) (D342)
