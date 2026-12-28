# 0004 — Direct-storage file manager and EPUB scroll reliability (v1.3)

- Status: Accepted and released in v1.3.0 (FROZEN revision 36, D316–D322)
- Date: 2026-12-27

## Context

v1.2 shipped with an in-app SAF browser that suffered from a two-button picker
layout (`Browse files` and `Browse folders`), a pinned-folder top row, tall
card-like rows, and a SAF child-enumeration bug that listed the tree root
instead of the current document. Direct on-device testing also exposed EPUB
continuous-scroll failure on Tearmoon Empire vol 1: native `scroll`, `spineEnd`,
and `internalLink` events were dropped because `MethodChannel.invokeMethod` was
called from the JavaBridge thread, and book CSS failed to load because the
HTML `<base href>` lacked a trailing slash. (D316) (D317) (D318)

## Decision

1. **All Files Access with SAF fallback.** On Android 11+ the app declares
   `MANAGE_EXTERNAL_STORAGE` and, when granted, lists Internal storage and
   mounted removable volumes directly in an in-app file manager. Direct books
   open through `"r"`-only `ParcelFileDescriptor`s as Tier 1 `DirectSource`.
   Existing pinned SAF tree grants stay as `Added folders` with `Add folder`,
   and SAF remains usable with All Files Access off. Direct-storage locations
   are internal `file:` handles only and are never displayed, logged, or
   exported. (D316) (AC-601) (AC-602) (AC-603) (AC-604) (AC-656)
2. **Coherent single-entry file manager.** Picker/Recents exposes one
   `Browse files` action (`Browse files and folders`) opening an in-place
   Platinum body: Locations → folder view with a tappable breadcrumb,
   folders-first natural sort, hidden dotfiles omitted, compact rows, no
   file-management actions, and one `Open as image folder` action. Settings
   area 1 keeps its title and `Grant folder access`, adding All files access
   status and `Manage file access`. SAF child enumeration uses the current
   document id. (D317) (AC-577)..(AC-600) (AC-608) (AC-645) (AC-651)
3. **EPUB event and base-URL repair.** `EpubPlatformView` dispatches the frozen
   six-event set on the Android main thread before channel invocation, uses a
   trailing-slash `<base href>`, guards null document roots in style JS,
   reapplies theme/typography after page finish, and does not send an initial
   zero-fraction scroll report that could overwrite a restored fine CFI. (D318)
   (AC-619)..(AC-625) (AC-680)..(AC-683)

## Consequences

- The app gains one sensitive permission (`MANAGE_EXTERNAL_STORAGE`) and keeps
  no `INTERNET` permission and no book-byte copies. (AC-617) (AC-618)
- Gate predicates were updated to allow only `MODE_READ_ONLY` direct PFD opens
  and to keep rejecting write modes, `file://` literals, and write APIs; tests
  and three flow selector lists were updated to the single-entry picker. (D320)
- v1.3.0 was released under D322 after local sweep, spec verifier, and signing
  gate PASS. Corpus rerun, device flows, and phone acceptance remain open
  loops.
