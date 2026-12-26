# Stage 5 Design Ledger (v1.1, D227)

Non-normative record. Two fresh read-only lenses: UX `ses_d4e42932fffe29TVxdQEUPGI22` and visual craft `ses_d4e42932dffeSzv3iv6zrG0FVu`.

| id | finding | disposition | receipt |
|---|---|---|---|
| UXL-01 | Re-pick deadlocked because controller `_busy` disabled browser controls | FIX | `LocusController._pickFile` clears `_busy` before `awaitBrowserPick`, restores after selection |
| UXL-02 | Browser file tap raced `completeBrowserPick` with `openUri` | FIX | `_openBrowserFile` returns immediately when `isBrowserPickPending`, letting awaiting flow consume selection |
| UXL-03 | Image-folder row opened parent `_browserUri` instead of tapped entry | FIX | `_openImageFolder(entry)` uses `entry.uri` and `treeGrant: entry.uri` |
| UXL-04 | Initial EPUB WebView showed blank page before loadHtml | FIX | `_loading` remains true through `_pushEpubHtml()` then clears |
| UXL-05 | EPUB scrubber jumped to unappended chapter | FIX | `_jumpToEpubProgress` loads target spine before `epubJumpCfi` |
| UXL-06 | `loadHtml` omitted spine ordinal and baseHref | FIX | Dart passes `index`; native derives `chapterBaseHref` from `EpubRenderer.baseUrl(ordinal)` |
| UXL-07 | Restored fine CFI overwritten by initial scroll event | FIX | `_pushEpubHtml` invokes `epubJumpCfi` with restored CFI when `_epubFraction > 0` |
| UXL-08 | Settings area 1 FutureBuilder rebuilt every frame and hid loading/error | FIX | stateful `_loadPins` with loading, error, Retry, and unpin refresh |
| UXL-09 | Browser pin load error hidden by missing `_pinsError` render | FIX | browser section renders `_pinsError` with Retry |
| UXL-10 | Pull-to-refresh in browser skipped children | FIX | `RefreshIndicator` also calls `_loadChildren(_browserUri)` |
| UXL-11 | 40dp default `TextButton` recovery actions | FIX | replaced with 48dp `BevelButton` (no tap sounds) in picker, message cards, and reader dialogs |
| UXL-12 | `LocusErrorAction.repick` without stale UUID did not enter pick mode | FIX | calls `awaitBrowserPick()` so selection re-links metadata |
| UXL-13 | No gesture tutorial | DEFER | No normative gesture-tutorial requirement; explicit ≥48dp controls and TalkBack labels suffice; record for Stage 9 human acceptance |
| UXL-14 | Revoked pin pruning leaves blank pinned row | DEFER | "Browse folders" re-grant action remains visible; extra pruning notice is beyond frozen copy |
| UXL-15 | Horizontal drag returning near start can turn page with wrong sign | DEFER | Low-severity edge case; precedence tests cover normative conflict pairs |
| UXL-16 | Disabled label blames format handlers during transient busy | DEFER | Transient during announced busy state; accurate for genuinely disabled P0 items |
| VC-01 | WebView theme followed OS night mode instead of selected readingTheme | FIX | `creationParams` carries `readingTheme`; exact dark #161514, light #F5F7FA, sepia #F3E7D1 paper |
| VC-02 | Native WebView ignored adjustable serif font size | FIX | `fontSize` and `textScale` injected into `themeHtml` CSS with 1.55 line-height |
| VC-03 | Dark header 3px double border | DEFER (rationale) | `headerBorder` bevelLight #8A9AA8 gives 4.00:1 vs headerEnd and 6.31:1 vs page; changing to #6E8291 breaks AA vs headerEnd (2.90:1) |
| VC-04 | Scrubber track/thumb contrast below 3:1 in dark and disabled states | FIX | active edge uses `bevelDark` in dark, `separation` otherwise; disabled thumb fill `onChrome` gives ≥3:1 against track in every theme |
| VC-05 | Rounded Material buttons with tap sounds | FIX | replaced with `BevelButton` across error/notice cards, dialogs, and Re-pick |
| VC-06 | Error/notice cards 37dp inset off 24dp column | FIX | card outer margin 11dp and `_cardOuterInset` 11dp |
| VC-07 | 3x dynamic type grows toolbar to 360dp | DEFER | Adaptive header geometry needs a broader chrome refactor; current 2x/3x tests show no overflow or truncation |
| VC-08 | Disabled P0 items kept bright glossy icon | FIX | `RetroIcon.disabled` uses AA-safe token with no gloss or shadow |
| VC-09 | Progress indicators used Material primary colors | FIX | all indicators use `tokens.accentOnSurface` and `tokens.progressTrack` |
| VC-10 | Rounded Material SwitchListTile in reader settings sheet | FIX | replaced with 48dp beveled checkbox row |
| VC-11 | Material SnackBar bookmark confirmation | DEFER | Transient 2 s confirmation with AA-safe colors; low visual weight |
| VC-12 | Cover decode targeted 128px for 48x64dp slot | FIX | target `64 * devicePixelRatio` clamped to 2048 |
| VC-13 | Uniform 2px outer frame rather than 2-tone raised bevel | DEFER | DC-14 permits 2px outer frames in #6E8291; 2-tone halves risk sub-3:1 edges |
| VC-14 | Browser format label unframed vs Recents FormatBadge | DEFER | Single bevel per section under DC-19; both AA-safe |

## Gate verification
`bash tool/sweep.sh` PASS 14 gates after fixes; `flutter build apk --debug` PASS.
