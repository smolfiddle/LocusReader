# v1.2 Stage 5 Design Ledger (UX and visual craft, non-normative)

Two deconflicted read-only subagents over Stage 4 fix commit `aa75ca2`.

## Fix round (implemented before Stage 6b/7)

| id | class | author | gate | finding | resolution |
|---|---|---|---|---|---|
| UX12-01 | UX-RESTORE | design-ux | Stage 5 UX + Stage 7 restore | `openResult` and `reload` replaced saved fine EPUB locator with chapter-start `f00000` | `LocusPlugin.openResult` preserves saved fine CFI and progress for EPUB |
| UX12-02 | UX-ERROR | design-ux | Stage 5 UX | Chapter failure surfaced generic repick error and reload showed false "source changed" | Chapter-specific copy with Reload action routed to `_loadPage` |
| UX12-03 | UX-BOOKMARK | design-ux | Stage 5 UX | Saved bookmarks invisible after reopen | Added `LibraryDb.listBookmarks`, `GET_BOOKMARKS`, `BookmarkRecord`, and `_seedBookmarked` seeding |
| UX12-04 | UX-SEARCH | design-ux | Stage 5 UX | Search prev/next stayed inside sheet, never reached chapter | `setSearchQuery` on view channel drives `window.find` to active match |
| UX12-05 | UX-TOOLBAR | design-ux | Stage 5 UX + narrow phone | 4 buttons plus progress badge overflow at 320dp / 3x | Moved search into existing Reader settings sheet, restoring v1.1 3-button fit |
| UX12-06 | UX-PROGRESS | design-ux | Stage 5 UX | Delayed scroll event could overwrite progress during scrubber/TOC/restore load | Guard `scroll` event on `_loading` and `_scrubberJumpInFlight` |
| UX12-07 | UX-RECOVERY | design-ux | Stage 5 UX | `_loading` dead-end if view id absent during CFI restore | `_flushPendingCfiRestore` and `_onEpubViewCreated` always clear loading |
| UX12-08 | UX-ZOOM | design-ux | §3.15.27 / D307 | No user-reachable illustration-scoped 4x zoom | Added image-target pinch zoom capped 4x with double-tap reset in shared bridge JS |
| VC12-01 | Theme sync | design-visual | Stage 5 visual craft | Initial WebView accent ignored creationParams | `EpubPlatformView` reads `accent` and `lineHeight` creationParams |
| VC12-02 | Layout occlusion | design-visual | Stage 5 visual craft | 4th toolbar button squeezed framed progress badge | Fixed with UX12-05 |
| VC12-03 | Stale label | design-visual | Stage 5 visual craft | Helper claimed device-only sizing above manual controls | Corrected copy to combined reading size plus accessibility scale |

## Deferred with rationale

| id | rationale |
|---|---|
| UX12-09 | Zoom error copy promises "Retry zoom" with only "Reset zoom". Cosmetic, path-free, recoverable; deferred to keep Stage 5 scope bounded. |
| UX12-10 | 300 ms center-tap delay while zoomed is intentional pan precedence under D187/D254. |
| UX12-11 | UXL-15 horizontal drag sign unchanged from v1.1 DEFER. |
| UX12-12 | VC-11 Material SnackBar unchanged from v1.1 DEFER. |
| UX12-13 | UXL-16 disabled-file label unchanged from v1.1 DEFER. |
| VC12-04 | Line-spacing increase button uses indent glyph; icon polish only, AA-safe and labeled. |
| VC12-05 | `onActiveMatchChanged` dead callback in sheet; no user-visible defect. |
| VC12-06 | VC-11 SnackBar bevel inconsistency already deferred in v1.1. |
| VC12-07 | Dynamic-type WebView 48 px cap vs Flutter fallback; adaptive-geometry deferral matching VC-07 in v1.1. |
| VC12-08 | Pre-existing FramedProgress border-token difference; both AA-safe. |
| VC12-09 | Pre-existing launch splash night-mode coupling outside v1.2 reader surfaces. |
