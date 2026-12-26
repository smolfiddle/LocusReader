# Feature: reader

Surface: opened directly by a `VIEW` intent for an enabled format, or from
Picker/Recents. Back closes the book and deletes `session.db`. (D8) (D58)
(D11) (AC-11)

## Contract

- `open` / `getPage(sessionId, pageIndex)` / `getToc` drive rendering;
  EPUB renders in the `locus/EpubView` platform view, other P0 formats return
  image or text payloads. (D18) (D53) (D63) (D39) (D12)
- Tap center toggles the toolbar (progress, TOC, bookmark, settings); edge
  taps and horizontal swipes turn pages. TOC and reader display settings are
  sheets, not additional surfaces. (D24) (D41) (AC-67) (AC-68) (AC-71)
- `updateProgress` on each page turn writes progress and the format's locator
  in one atomic transaction. (D7) (D22) (D71) (AC-120)
- `toggleBookmark`, `addAnnotation`, and `getAnnotations` persist bookmarks,
  highlights, and notes per book and locator. (D26) (AC-38) (AC-39) (AC-40)
- Launch default is dark with the ice accent; light and sepia themes and four
  AA-safe accent swatches are selectable from the Reader toolbar and Settings.
  System day/night is not followed. (D100) (D101) (D102) (D145) (D146)
  (D158) (AC-72) (AC-125) (AC-127) (AC-162) (AC-172)
- `reload` handles a detected external edit of a seekable source after user
  confirmation; `close` releases the session. (D79) (D85) (D11)

## States

- Empty: no page rendered when a sequential ZIP or non-linearized PDF needs
  bytes past the cap; bounded-cache notice shown, metadata retained. (D56)
  (D35) (AC-21) (AC-22)
- Loading: far-page jump keeps the current page rendered with a loading
  indicator while missing chunks arrive. (D12) (D35) (AC-26)
- Error: bounded-cache notice; "page beyond cache cap" after a 5 s beyond-cap
  wait; "stream interrupted" after a 10 s in-cap writer stall; "source
  unavailable" banner for a deleted Tier 3 source; unrecoverable-source error
  for a deleted Tier 1/2 source; external-edit reload offer with locators
  clamped if structure changed. Post-cap and stall notices preserve a displayed
  page only when a page is displayed. (D35) (D77) (D82) (D40) (D60) (D79)
  (D84) (D85) (AC-25) (AC-90) (AC-108)
- Every failure writes to the local diagnostic log. (D44) (AC-74)

Accessibility: TalkBack labels, ≥48dp touch targets, and dynamic type on
toolbar, sheet, and page controls. (D42) (AC-75) (AC-76) (AC-77)
