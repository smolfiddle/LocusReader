# v1.1 Frozen Interfaces (Stage 2, D217-D224)

Harness-owned shared surfaces, frozen before parallel fan-out. Workers MUST NOT edit these files; they request changes in their receipts.

## Method channel (`LocusChannel.kt` and `lib/core/contracts.dart`)

| Method | Args | Result |
|---|---|---|
| `browserRoots` | none | `List<Map<String, Any>>` `{uri, label}` |
| `browserChildren` | `uri` | `{children: List<Map<String, Any>>}` with `{uri, name, mime, size, isDir, enabled, format?}` entries (v1.3 envelope per `docs/V13-INTERFACES.md`) |
| `pinTree` | `uri` | `{pinned: bool}` or BridgeFailure `GRANT_MISSING` |
| `unpinTree` | `uri` | `{pinned: bool}` |
| `cover` | `uri`, optional `format` | `{data: base64, width, height}` or `COVER_UNAVAILABLE` |
| `pageAtScale` | `sessionId`, `pageIndex`, `scale` | same shape as `getPage` plus `scale` |
| `epubEvent` (native→Dart) | `viewId`, `event` ∈ {`scroll`, `centerTap`, `spineEnd`, `pageFinished`, `chapterLink`, `internalLink`} per `docs/V13-INTERFACES.md`, `payload` | none |
| `epubAppend` (Dart→native) | `viewId`, `html` | `{ok: bool}` |
| `epubJumpCfi` (Dart→native) | `viewId`, `cfi` | `{ok: bool}` |

## Kotlin renderer seam (`PageRenderer.kt`)

- `pageCount(source)`, `render(source, index)`, `toc(source)`, `pageForLocator(source, locator)` unchanged.
- `renderAtScale(source, index, scale)` default delegates to `render`; override for PDF zoom and bounded image re-decode (4096 px, 16 MP).
- `cover(source)` returns `RenderedPage?` (kind `image`, base64 `data`) or null; never writes disk.
- `cfiAtScroll(source, index, fraction)` and `scrollForCfi(source, cfi)` implement fine-grained CFI with intra-chapter scroll fraction.

## Dart data classes (`lib/core/contracts.dart`)

`BrowserEntry`, `PinEntry`, `CoverResult` with `fromMap` constructors.

## No-copy and privacy invariants

`"r"`-only PFD, `SeekableSource`-only parsers, no book bytes outside memory or `session.db`, WebView `no-store` and cache deletion on close, in-memory redacted diagnostic log, all backup domains excluded. Internal read-only `file:` handles for direct storage per §3.16 and `docs/V13-INTERFACES.md` supersede the earlier blanket no-`file://` clause; they are never displayed or handed to another app. (D316)
