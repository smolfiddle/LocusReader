# Stage 4 Audit Ledger (v1.1, D226)

Non-normative record. Two fresh read-only lenses over the integrated Stage 2 tree: correctness `ses_d4e56f6b1ffelAJ1qwh34dEAfP` and security `ses_d4e56f6b1ffd09k4Aw0cVbmUeJ`.

| id | finding | disposition | receipt |
|---|---|---|---|
| AUD-01 | `epubAppend`/`epubJumpCfi` on `locus/bridge` fell through to UNIMPLEMENTED | FIX | `LocusPlugin.kt` now dispatches both via `epubViews` registry to active `EpubPlatformView.appendHtml`/`jumpToCfi` |
| AUD-02 | EPUB scroll CFI hardcoded spine ordinal 0 | FIX | `EpubPlatformView` tracks `spineOrdinal`, reports per-chapter fraction, calls `EpubRenderer.cfiAtScroll(source, spineOrdinal, safe)` |
| AUD-03 | EPUB CFI jump ignored chapter ordinal | FIX | `jumpToCfi` decodes `(ordinal, fraction)` via `EpubRenderer.scrollForCfi` and scrolls to `section[data-spine]` plus intra fraction |
| AUD-04 | PDF render/pageCount bypassed session Pdfium handle | FIX | `ActiveSession.pageCount()` and `render()` route through `pdfSession` when present |
| AUD-05 | Re-pick with no URI failed with PICKER_RETIRED | FIX | `startPickFile` notifies `startBrowserPick`; `LocusController.awaitBrowserPick`/`completeBrowserPick` returns one-off SAF selection from in-app browser |
| AUD-06 | Reopen magic sniffing never invoked with source | FIX | `openSource` opens short-lived `"r"` `SeekableSource` and feeds `FormatDetector.detect(mime, name, storedFormat, probe.source)` |
| AUD-07 / S4-03 | `prunePins` had no production call sites | FIX | `pruneRevokedPins()` called at startup, `BROWSER_ROOTS`, and `checkReadPermission` failure; `grants_gate.py` checks call site |
| AUD-08 | legacy `books.folder_grant` still written on open/merge | FIX | removed from INSERT/ON CONFLICT/UPDATE in `LibraryDb`; reads use `pinned_grants` |
| AUD-09 | deferred progress had no conflict rule or `affectedRows == 1` assertion | FIX | monotonic timestamp rule in `flushPendingProgressLocked`, local outcome code logged, `UPDATE_PROGRESS` throws on `affected != 1` |
| AUD-10 | directory image-folder token mismatch | FIX | `hasImageChild` classifies directories as `image_folder` only when an image child exists; W5 accepts `image_folder` |
| AUD-11 | EPUB relative hrefs lacked per-spine base URL | FIX | per-spine `<base href>` injected in `themeHtml`, `virtualAsset` resolves via `readAsset(spineOrdinal, path)` |
| AUD-12 | edge taps above 1x did not pan | FIX | `_handleTapUp` calls `_panByContent` for edge taps when zoomed |
| AUD-13 | mechanical ACs declared `manual` and gate check weak | DEFER (rationale) | `ac-runner.py` schema only accepts flow/manual/waived, so declaring AC-382..401 as `flow` before Stage 7 executes real flows would fabricate evidence. Each now carries an explicit `gate` field and `gate-receipts.py verify-ac` PASS; Stage 7 must convert them to executed flows with receipts. |
| AUD-14 | live 39-file corpus receipt absent | DEFER (harness) | Requires explicit `LOCUS_CORPUS_ROOT` and Stage 7 driver run; blocks v1.1 release eligibility (AC-275) |
| AUD-15 / S4-02 | diagnostic log accepted exception text and paths | FIX | `LogBuffer.kt` and `lib/core/logging.dart` store only fixed codes plus bounded numeric/category fields |
| AUD-16 | transient blank WebView on initial EPUB open | DEFER (Stage 5 polish) | Not a page-turn viewport resize (AC-260); fold into UX polish |
| AUD-17 | duplicate `epubEvent` on two channels | FIX | `emitEpubEvent` now posts only on `locus/epubView/$viewId` |
| AUD-18 | stale HANDOFF hashes | FIX | refreshed at gate close (D226) |
| AUD-19 | DTD/XXE check | DEFER (no defect) | Compliant with AC-245..254 and AC-286..289; JVM tests pass |
| S4-01 | WebView cache deletion incomplete | FIX | `webView.clearCache(true)`, destroy, and synchronous deletion of `app_webview`, `WebView`, and code-cache dirs on dispose |
| S4-02 | log redaction | FIX | see AUD-15 |
| S4-03 | revoked pin pruning | FIX | see AUD-07 |
| S4-04 | one-off read grant retained on close | FIX | `transientGrants` tracked on single-document VIEW and revoked in `closeSession` |
| S4-05 | EPUB cover decode missing allocator bounds | FIX | `ALLOCATOR_SOFTWARE` and `setOnPartialImageListener { false }` added in `EpubRenderer.decodeCover` |
| S4-06 | WebView JS bridge trusted-origin scope | DEFER (accepted risk) | Inherent to D217 virtual-origin bridge; no file, network or arbitrary native action exposed |
| S4-07..S4-15 | XXE, hidden copies, archive bombs, PDF shim, backup, manifest, SAF scope, UI/export, secrets | DEFER (no defect) | Verified clean by security lens and `tool/no_copy_gate.py`, `tool/grants_gate.py`, `tool/no_media_gate.py` |

## Gate verification
`bash tool/sweep.sh` PASS 14 gates (72 Flutter tests, 26 JVM tests, 0 analyzer issues, 0 secret findings), `flutter build apk --debug` PASS, `scope-check.py` PASS.
