# v1.2 Stage 4 Audit Ledger (correctness and security)

Two fresh read-only subagents, deconflicted axes, over integrated Stage 2 commit `e7264b5`. All findings are `fix`; none auto-accepted without an independent gate (Gate Law).

| id | class | author | gate | evidence | decision |
|---|---|---|---|---|---|
| C-01 | Omission | Stage4-correctness-lens | Stage 7 device browsing + JVM integration test | `LocusPlugin.kt:80,177-201,570-591`; `EpubPlatformView.kt:771-775` never registers created views in `epubViews`, so `EPUB_APPEND` and `EPUB_JUMP_CFI` always reply `VIEW_CLOSED` | fix |
| C-02 | Omission | Stage4-correctness-lens | Stage 7 >768 KiB browsing + binder transport test | `reader_screen.dart:840-853,904-925`; `EpubPlatformView.kt:183-193,340`; `LocusPlugin.kt:570-580,1318-1327` still send full chapter HTML and Base64 over Binder | fix |
| C-03 | Omission | Stage4-correctness-lens | JVM active-document reuse test + Stage 7 PT/PSS | `EpubPlatformView.kt:85,428,462` call PageRenderer overrides that reopen ZipFile per scroll instead of `EpubRenderer` instance methods | fix |
| C-04 | Omission | Stage4-correctness-lens | JVM standalone-DOCTYPE asset test + Stage 7 EPUB2 titles | `VirtualAssetResolver.kt:373-399` rejects standalone DOCTYPE prologs that W1 `EpubRenderer.kt:558-601` strips, dropping local refs and assets | fix |
| C-05 | Omission | Stage4-correctness-lens | JVM container.xml DOCTYPE sniff test | `FormatDetector.kt:462-476` rejects container.xml containing `<!doctype`, misclassifying valid EPUB as CBZ | fix |
| C-06 | Omission | Stage4-correctness-lens | Flutter production `_composeFineCfi` test + Stage 7 restore | `reader_screen.dart:2326-2337,1289-1293` conflates linear ordinal with raw itemref index and pairs current chapter step with target ordinal | fix |
| C-07 | Harness hazard | Stage4-correctness-lens | Stage 7 independent receipt audit (AUD-13) | `run_corpus_device.py:411-416,435-442,486-511`; `corpus_gate.py:248-268,297-308` tautological `opf_cover_match`, `viewport_fixed`, and source-derived text/image counts | fix |
| C-08 | Omission | Stage4-correctness-lens | JVM handle-leak test + Stage 7 PSS | `LocusPlugin.kt:628-652,1156-1167` never close transient `ArchiveSessionCache` handles after cover and repick probes | fix |
| C-09 | Concurrency | Stage4-correctness-lens | JVM concurrency test + Stage 7 large chapter | `EpubPlatformView.kt:67,72,74,75` shared mutable fields lack `@Volatile` or lock across channel, WebView IO, and main threads | fix |
| SEC-V12-01 | WebViewTrustBoundary | Stage4-security-attacker-lens | Stage 7 bridge instrumentation + JVM sanitizer bypass test | `EpubPlatformView.kt:132,328,521-525,566-569,662-668,766,678-680`: unescaped `<base href>`, unfiltered `<link onload>`, `/`-separated `on*=` bypass lets book JS call trusted `LocusEpubBridge` | fix |
| SEC-V12-02 | BinderTransport | Stage4-security-attacker-lens | AC-490/493/497 binder-safe control-message gate | duplicate of C-02 for `loadHtml` and `epubAppend` up to 8 MiB | fix |
| SEC-V12-03 | BinderTransport | Stage4-security-attacker-lens | AC-491/492/496 Base64 payload gate | `PdfiumBridge.kt:249-257`, `LocusPlugin.kt:1318-1327,558-561,643-648`, `reader_screen.dart:456-470` unbounded Base64 replies for `getPage`, `pageAtScale`, and `cover` | fix |
| SEC-V12-04 | DiagnosticLogRedaction | Stage4-security-attacker-lens | AC-306/308/309/310 + LogBuffer allowlist test | `ArchiveValidator.kt:119,175,177,392,396,484`, `ImageFolderRenderer.kt:75`, `ArchiveRenderer.kt:290,292,300,303`, `LocusPlugin.kt:1246,1271-1275`, `MainActivity.kt:27` interpolate book-derived names, URIs, or exception text that `LogBuffer.kt:14,20` can retain as uppercase tokens | fix |
