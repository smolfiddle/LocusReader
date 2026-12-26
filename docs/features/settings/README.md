# Feature: settings

Surface: reached from Picker/Recents via the gear navigation; contains
exactly six areas and no "import folder" control. The reader toolbar opens a
settings sheet, not this surface. (D9) (D70) (D41) (AC-73) (AC-56) (AC-71)

## Contract

| Area | Bridge action | Decision |
|---|---|---|
| SD card access / folder grants | `takeTreeGrant()` → `ACTION_OPEN_DOCUMENT_TREE`; persist into `folder_grant` | (D64) (D38) (AC-58) (AC-59) |
| Format handlers | `enabledFormats()` / `setEnabledFormats()` gate in-app `VIEW` handling of claimed MIME types and extensions | (D51) (D58) (AC-57) |
| Reading theme | Dark default, light and sepia selectable, and four AA-safe accent swatches via `readingTheme`/`setReadingTheme` and `accent`/`setAccent` (system day/night ignored) | (D100) (D101) (D102) (D145) (D146) (D147) (D158) (AC-72) (AC-125) (AC-126) (AC-128) (AC-162) |
| Session cache cap | Configurable cap, default 256 MB | (D9) (D35) |
| Clear recent books | `clearRecents()` and `exportMetadata()` JSON export inside this area | (D29) (D70) (AC-54) |
| About / privacy | Privacy statement and `logs()` local-only diagnostic log viewer inside this area | (D44) (D70) (AC-55) |

## States

- Empty: no tree grant yet, no enabled overrides, no recent rows to clear, or
  no diagnostic log entries. (D64) (D58) (D29) (D44)
- Loading: tree-grant prompt, metadata export, clear recents, and log retrieval
  in flight. (D64) (D29) (D44)
- Error: grant declined or database write failure rolls back atomically and
  appends a local-only diagnostic entry; error copy names the recovery action.
  (D22) (D44) (D70) (DC-10) (AC-121)

Accessibility: TalkBack labels, ≥48dp touch targets, and dynamic type on all
six areas and their controls. (D42) (DC-5)
