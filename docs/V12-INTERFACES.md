# v1.2 Frozen Reader Interfaces (D309)

Frozen normative schema mirror of `spec/spec.md` §3.15 and §5.1. v1.1 rows in `docs/V11-INTERFACES.md` remain active for browser, pinned grants, tap forwarding, and `PageRenderer.kt`; the rows below supersede only the large-payload and EPUB view-sync contracts.

| Channel / surface | Method or payload | Contract | Decision |
|---|---|---|---|
| `MethodChannel("locus/bridge")` | `open`, `getPage`, `cover`, `pageAtScale` | Control message only. Any chapter HTML, zoomed bitmap, or cover larger than 768 KiB raw is delivered via the virtual asset resolver, an `ashmem` `ParcelFileDescriptor` shared buffer, or a native texture handle with a control message under 900 KiB raw; no large Base64 `MethodChannel` reply. Failures propagate to Dart and clear `_loading`. | (D293) (D309) (D311) |
| `MethodChannel("locus/epubView/<id>")` | `loadHtml` | Arguments `html` and `chapterOrdinal`. Kotlin sets `spineOrdinal = chapterOrdinal`, derives `chapterBaseHref` from that chapter's document directory, emits `<section data-spine="chapterOrdinal">`, and injects one shared stylesheet and one shared scroll bridge script. Never resets to ordinal 0. | (D242) (D261) (D286) (D309) |
| `MethodChannel("locus/epubView/<id>")` | `epubAppend` | Arguments `viewId` and `html`; body-only merge with one shared stylesheet and bridge script, serialized by append queue and generation token. | (D249) (D274) |
| `MethodChannel("locus/epubView/<id>")` | `epubJumpCfi` | Argument `cfi` in the form `epubcfi(/6/<2*(rawItemrefIndex+1)>[id]!/2[c<linearOrdinal>:f<00000..10000>])`; targets `section[data-spine="linearOrdinal"]` after `onPageFinished`. | (D303) (D271) |
| `MethodChannel("locus/epubView/<id>")` | `setReadingTheme` | View-scoped theme update (`dark`, `light`, `sepia`, accent swatch) applied to WebView CSS variables without reloading the chapter. | (D294) (D309) |
| `MethodChannel("locus/epubView/<id>")` | `setTypography` | View-scoped serif font size and line height applied to WebView root CSS variables with `!important`, without reloading the chapter. | (D295) (D309) |
| `VirtualAssetResolver` | `(sessionId, chapterOrdinal, normalizedHref)` | Resolves XHTML hrefs relative to their own document directory and OPF manifest hrefs relative to the OPF directory, with a case-insensitive normalized ZIP entry index, traversal rejection, and direct `SeekableSource.read` with `Cache-Control: no-store`. | (D240) (D241) (D261) |
| `ReadingModel` | `ReadingSpan` | Lazy ordered record `{index, title, kind: html|raster|text, bytes-or-asset-ref, locator}` emitted by format adapters over `SeekableSource`, with no book bytes written outside `session.db`. | (D232) (D236) (D260) |
| `tool/xhtml-entities.json` | 252-name table | Exact 252 HTML4/XHTML names plus XML apos (253 total) to decimal codepoint mapping, applied before the fail-closed XML re-scan. | (D305) (D310) |
