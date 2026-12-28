# Feature: reader

Surface: opened directly by a `VIEW` intent for an enabled format, from the
in-app file manager (direct storage or added SAF folders), or from
Picker/Recents. Back closes the book, deletes `session.db`, deletes
WebView-created cache directories, and revokes transient URI grants. (D8)
(D11) (D58) (D175) (D179) (D217) (D222) (D316) (D317) (AC-11) (AC-281)
(AC-299) (AC-596)

## Contract

- `open` / `getPage(sessionId, pageIndex)` / `getToc` drive rendering,
  EPUB renders in the `locus/EpubView` platform view, and other P0 formats
  return image or text payloads. Direct local files open as Tier 1
  `DirectSource` through `"r"`-only `ParcelFileDescriptor`s; added folders keep
  SAF tier selection. `open` accepts `formatHint: image_folder` for direct
  image folders. (D12) (D18) (D39) (D53) (D63) (D316) (AC-601) (AC-653)
  (AC-666)
- `getPage` Base64-bounds only image payloads through the bounded render
  loop with sub-1 scale ceilings and the PDF 1.5x default scale, returns text
  and HTML payloads unchanged, serializes active EPUB document access, and maps
  oversized pages to Reload rather than Re-pick. (D385) (D389)
- Reader has two global modes, Horizontal and Vertical, selectable for every
  format from the Reader toolbar and Reader settings sheet and persisted across
  launches, defaulting to Vertical; legacy stored values tap and scrollSwipe
  map to Horizontal and Vertical. Horizontal mode fits one full page, turns
  instantly by edge tap or horizontal swipe, leaves vertical drag inert, and
  advances EPUB instantly by one screenful. Vertical mode lays paged and flowing
  formats out as a continuous vertical list fitted to viewport width with lazy
  append, natural free vertical scroll, instant horizontal swipe page or
  screenful turns, no left/right edge-tap turns, and continuous vertical EPUB
  chapters. Center tap still toggles the toolbar in both modes. The toolbar
  mode button opens a Reading mode sheet using the same ReaderModeSelector
  square bevel segments, icons, labels, and checked state as Reader settings.
  (D323) (D324) (D326) (D341) (D355) (D356) (D367) (AC-699)..(AC-713)
  (AC-835)..(AC-838) (AC-984)..(AC-986)
- Image-bearing Horizontal page turns prefetch previous, current, and next
  decoded pages in a separate bounded three-entry in-memory cache and swap
  cached pages instantly without awaiting the bridge; every horizontal page
  turn and screenful jump is instant with no slide animation. Book bytes are
  never written to disk for prefetch. Horizontal-mode image formats use a white
  reading page background. Vertical-mode continuous image loading keeps the
  spinner placeholder while serializing one in-flight priority request around
  the viewport center, protects desired and visible entries from eviction, and
  discards stale responses. (D325) (D340) (D356) (D369)
  (AC-720)..(AC-727) (AC-831)..(AC-834) (AC-991)..(AC-995)
- EPUB uses a fine-grained CFI locator encoding chapter ordinal plus
  intra-chapter scroll fraction on a continuous 0.0 to 1.0 scale in both modes.
  Spine items load sequentially through the virtual asset loader
  over `SeekableSource` within an in-memory spine LRU of at most 4 spine
  documents or 4 MB of HTML and assets, with per-document base URL resolution
  and transactional reload rollback. No merged or extracted HTML is written to
  disk. Native WebView single-finger vertical drags reach scroll, cover pages
  do not trap dragging, and the per-view reading mode updates without reload.
  (D176) (D182) (D183) (D189) (D222) (D326) (D341) (D344) (AC-215) (AC-216)
  (AC-217) (AC-218) (AC-239) (AC-316) (AC-317) (AC-318) (AC-319) (AC-728)..(AC-734)
- Native `epubEvent` events are exactly `scroll`, `centerTap`, `spineEnd`,
  `pageFinished`, `chapterLink`, and `internalLink`, dispatched on the Android
  main thread before `MethodChannel.invokeMethod`; asset and external-link
  failures remain local `LogBuffer` codes. The sanitized document `<base href>`
  ends with a trailing slash so relative book stylesheets resolve through
  `VirtualAssetResolver`. Theme and typography JS guards a null document root
  and reapplies after page finish; the bridge emits no initial zero-fraction
  report that could overwrite a restored fine CFI. Tearmoon Empire vol 1
  Premium Ver.epub scrolls across chapter boundaries and restores progress
  after close or reopen in emulator receipts. (D318) (AC-619)..(AC-627)
  (AC-680)..(AC-683)
- The EPUB WebView keeps `LOAD_NO_CACHE`, `allowFileAccess=false`,
  `allowContentAccess=false`, and `blockNetworkLoads=true`, with JavaScript
  enabled solely for the narrow trusted-origin bridge reporting scroll
  fraction, CFI, spine append, and center-tap payloads normalized to the
  0.28/0.72 tap bands. All intercepted responses carry
  `Cache-Control: no-store`, WebView HTTP, code, and DOM caches are disabled,
  WebView-created cache directories are deleted on session close, and native
  center-tap forwarding disables competing Dart tap handling while the WebView
  is active. (D171) (D183) (D184) (D217) (D222) (AC-219) (AC-220) (AC-221)
  (AC-222) (AC-223) (AC-224) (AC-276) (AC-277) (AC-278) (AC-279) (AC-280)
  (AC-281) (AC-282) (AC-283) (AC-284) (AC-285)
- Center tap toggles the Reader toolbar whose top row holds back, title, reading
  mode, reading theme, and Reader settings and whose second row has restored
  Table of contents, Bookmark, and Highlight and note controls; the reading mode
  button opens the shared Reading mode selector sheet. Horizontal mode edge taps
  and horizontal swipes turn pages at 1x; Vertical mode disables edge taps while
  horizontal swipe still turns pages; forwarded native EPUB center taps use the
  same toggle. Reader display settings are sheets, not additional surfaces.
  Toolbar auto-hide pauses while accessibility focus is inside the toolbar.
  (D24) (D41) (D184) (D222) (D355) (D357) (D367) (D368) (AC-67) (AC-68)
  (AC-71) (AC-224) (AC-367) (AC-984)..(AC-989)
- The framed Reader progress bar is a bottom-strip scrubber shown only while
  the Reader toolbar is visible, with a compact percentage badge and a 48dp hit
  envelope around the 24dp bar; it is hidden from paint, semantics, and pointer
  handling while the toolbar is hidden, text/list bottom padding is gesture
  inset plus 16dp, text top padding is the top system inset plus 16dp on single
  pages, continuous text lists, and native EPUB while image formats stay
  full-bleed, and no transient bottom loading progress bar appears during
  page loads. Drag positions map to chapters, page indices, or
  `(chapterOrdinal, intraChapterFraction)` on the continuous EPUB scale.
  Scrubber drag takes precedence over page swipe, an in-flight scrubber jump
  disables re-drag, and fixed-size viewport loading stays intact. (D185) (D189)
  (D195) (D202) (D222) (D368) (D373) (D384) (D385) (AC-225) (AC-226) (AC-227) (AC-318)
  (AC-335) (AC-336) (AC-359) (AC-381) (AC-987) (AC-990) (AC-1008)..(AC-1010) (AC-1058)..(AC-1062)
- Reader settings updates serif text size (10 to 48), line spacing (1.0 to 2.4),
  and text side padding (16 to 48, default 24dp) live through steppers and
  numeric entry dialogs; values persist globally through appearance bridge
  methods and apply to EPUB, TXT, HTML, and Markdown while images stay
  full-bleed. (D366) (AC-749) (AC-972)..(AC-983)
- Pinch zoom applies to CBZ, PDF, and image folders only, with a maximum
  factor of 4x. The permanent Page zoom overlay is removed: zoom controls live
  in Reader settings, and a 48dp square Reset zoom control appears only above
  1x independent of toolbar visibility. Reading content is full-bleed
  edge-to-edge with no permanent 24dp inset or reserved toolbar strip; images
  fit the full viewport with contain, text uses configurable side padding
  defaulting to 24dp, and the toolbar overlays content. (D327) (D329) (D366)
  (AC-734)..(AC-739) (AC-747)..(AC-752) On-demand higher-resolution decode or PDF re-render is capped
  at 4096 px per dimension and 16 MP per image in memory, with no on-disk tile
  cache. Above 1x zoom, edge taps and horizontal swipes pan instead of turning
  pages, both double-tap and an explicit visible ≥48dp button reset zoom to
  1x, pinch takes precedence over horizontal drag, and pan offset resets on
  page turn or format change. (D176) (D186) (D187) (D188) (D208) (D220)
  (D222) (AC-228) (AC-229) (AC-230) (AC-231) (AC-232) (AC-233) (AC-234)
  (AC-235) (AC-236) (AC-237) (AC-238) (AC-324) (AC-325) (AC-331) (AC-332)
  (AC-365) (AC-366) (AC-380)
- Close, system back, and app pause, inactive, or detached state flush pending
  reading progress before session close; paged formats restore the saved page,
  EPUB restores the saved fine CFI scroll, and continuous vertical lists store
  an `@fraction` suffix on the page locator so page and within-page offset
  restore; pageForLocator ignores the suffix. (D359)
- `updateProgress` on each page turn writes progress and the format's locator
  in one atomic transaction. On a Tier 3 reopen, `library.db` progress writes
  are deferred as `(progress, locator, eventTimestamp)` pairs until
  `backfillHash` resolves the content hash. The latest pair by monotonic event
  timestamp is applied or discarded in the same transaction under an explicit
  conflict rule, with serialized alias resolution, `affectedRows == 1`, and a
  locally logged outcome. (D7) (D22) (D71) (D190) (D222) (AC-120) (AC-311)
  (AC-312) (AC-313) (AC-314) (AC-315)
- `toggleBookmark`, `addAnnotation`, and `getAnnotations` persist bookmarks,
  highlights, and notes per book and locator. (D26) (AC-38) (AC-39) (AC-40)
- Launch default is Light retro Platinum (#E6E9ED chrome, #F5F7FA page, navy header) with the ice accent, while dark and sepia themes and
  four AA-safe accent swatches are selectable from the Reader toolbar and
  Settings. Stored choices persist and system day/night is not followed. Reader toolbar glyphs resolve
  through `LocusHeaderScope`-aware `accentOnHeader`, and disabled glyphs use
  token-defined AA-safe colors instead of opacity dimming. (D100) (D101)
  (D102) (D145) (D146) (D158) (D221) (D222) (D383) (AC-72) (AC-125) (AC-127)
  (AC-162) (AC-172) (AC-368) (AC-369) (AC-1054)..(AC-1057)
- `reload` handles a detected external edit of a seekable source after user
  confirmation. `epubAppend` and `epubJumpCfi` support sequential spine load
  and scrubber jumps. `close` releases the session, closes the session-scoped
  Pdfium handle, and deletes WebView cache directories. (D11) (D79) (D85)
  (D183) (D194) (D217) (D220) (AC-281) (AC-320) (AC-321) (AC-322) (AC-323)

## States

- Empty: no page rendered when a sequential ZIP or non-linearized PDF needs
  bytes past the cap. A bounded-cache notice is shown and metadata is
  retained. (D35) (D56) (AC-21) (AC-22)
- Loading: far-page jump and scrubber jump keep the current page rendered with
  the loading indicator overlaying a fixed-size page viewport so the rendered
  image never resizes or recenters while missing chunks arrive. (D12) (D35)
  (D195) (D222) (AC-26) (AC-260) (AC-335)
- Error: bounded-cache notice with actionable copy on Tier 3 cap overflow,
  "page beyond cache cap" after a 5 s beyond-cap wait, "stream interrupted"
  after a 10 s in-cap writer stall, "source unavailable" banner for a deleted
  Tier 3 source, unrecoverable-source error for a deleted Tier 1/2 source,
  external-edit reload offer with locators clamped if structure changed, and
  retry or reset copy without user blame on bounded zoom re-decode failure.
  Post-cap and stall notices preserve a displayed page only when a page is
  displayed. No error banner displays a file path. (D30) (D34) (D35) (D40)
  (D60) (D77) (D79) (D82) (D84) (D85) (D200) (D222) (AC-25) (AC-66) (AC-90)
  (AC-108) (AC-241) (AC-333) (AC-334)
- Every failure writes a fixed error code and bounded numeric or category
  fields to the redacted in-memory diagnostic ring buffer, never raw
  `content://` URIs, file paths, display names, archive entry paths, or
  book-derived exception text. (D44) (D222) (AC-74) (AC-306) (AC-307)
  (AC-308) (AC-309) (AC-310)

Accessibility: TalkBack labels, ≥48dp touch targets, and dynamic type on
toolbar, sheet, and page controls. The scrubber exposes slider semantics,
`valueText` naming chapter ordinal, page index, or percent, and increase and
decrease step actions. Zoom controls expose zoom-in, zoom-out, and a
TalkBack-safe zoom-reset action independent of double-tap, announce zoom
factor and bound state, expose pan actions above 1x, and suppress page-turn
semantics above 1x. (D42) (D187) (D199) (D221) (D222) (AC-75) (AC-76)
(AC-77) (AC-264) (AC-265) (AC-266) (AC-267) (AC-268) (AC-269) (AC-354)
(AC-355) (AC-356) (AC-357) (AC-358) (AC-360) (AC-361) (AC-362) (AC-363)
(AC-364) (AC-366) (AC-378)
