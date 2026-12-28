# Locus Reader v1.3.0 Release Notes

Locus Reader 1.3.0 replaces the confusing picker with a coherent in-app file manager and repairs EPUB continuous reading on real multi-chapter books such as Tearmoon Empire. The interface keeps its Platinum visual language and four-surface structure.

## Reading engine fixes

- EPUB native bridge events now dispatch on the Android main thread before crossing the per-view MethodChannel. Scroll progress, spine-end append, internal links, center tap, page finish, and chapter links are delivered reliably.
- The sanitized EPUB document base URL ends with a trailing slash so relative in-book stylesheets resolve through the virtual asset resolver. Book CSS now renders correctly.
- Theme and typography script updates guard a missing document root during load and reapply after page finish.
- Removed the initial zero-fraction scroll report so restoring a fine CFI no longer gets overwritten by a chapter-start position.
- Verified on the API 36 emulator with Tearmoon Empire vol 1 Premium Ver.epub: vertical scroll crosses chapter boundaries, book styling applies, progress advances, and close and reopen preserves the fine locator.

## Coherent file manager

- Picker/Recents now has one primary `Browse files` action (TalkBack `Browse files and folders`). The second `Browse folders` button and the pinned-folder top row are gone.
- The in-app file manager stays inside the Picker/Recents body:
  - Locations lists Internal storage, mounted removable volumes, and `Added folders`, plus `Add folder` and `Allow file access`.
  - Folder views show a tappable breadcrumb, folders-first natural sorting, hidden dotfile omission, compact rows with format and human-readable size, and one `Open as image folder` action for folders containing images.
  - Disabled P0 formats are dimmed with `Settings → Format handlers` semantics. Image files inside a folder are informational rows that direct you to `Open as image folder`.
  - There are no rename, copy, move, delete, share, or create-folder actions.
- Android All files access (`MANAGE_EXTERNAL_STORAGE`) enables direct read-only browsing of Internal storage and SD cards. Books open through `"r"`-only `ParcelFileDescriptor` reads as Tier 1 `DirectSource`. SAF folder grants remain as `Added folders` with `Add folder`, and SAF stays usable when All files access is off.
- Settings area 1 keeps `SD card access / folder grants` and `Grant folder access`, adds All files access status and `Manage file access`, and keeps the added-folder list with Unpin.
- Fixed SAF child enumeration to read children of the current document id, so subfolder navigation works.
- Direct-storage rows store `authority=local`, null `provider_root`, and an internal `file:` handle. Absolute filesystem paths are never displayed in the UI, error copy, diagnostic log, or exported metadata JSON.

## Invariants preserved

- Absolute no-copy invariant, `"r"`-only descriptors, `SeekableSource`-only parsers, metadata-only `library.db`, and no `INTERNET` permission.
- Dark launch default with light and sepia themes, configurable AA-safe accent swatches, four surfaces, and quiet Platinum chrome.
- v1, v2, and v3 APK signing with the pinned D314 certificate `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`. Upgrading from v1.2.0 works in place. Installing over v1.1.0 still requires uninstalling v1.1.0 first because of the v1.2 signing identity change.

## Acceptance

- Contract: `spec/spec.md` FROZEN revision 36, D1–D322, 0 OPEN, 698 single-claim acceptance criteria.
- Cold spec review closed with no blockers or majors in `spec/review-findings-v13.md`.
- Local sweep: `bash tool/sweep.sh` PASS 14 gates, including 94 Flutter tests, 40 JVM unit tests, zero analyzer issues, zero secret findings, and gate selftests.
- Spec gates: `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (698 ACs accounted).
- Signing gate: `EXPECTED_VERSION=1.3.0 EXPECTED_CODE=6 bash tool/verify-release-signing.sh` PASS for v1 JAR, v2, v3, pinned certificate, version metadata, no `INTERNET` permission, and third-party notices parity.
- Emulator receipts: direct and SAF file browsing, All files access settings flow, direct image folder open, Tearmoon EPUB scroll and restore, and Settings controls documented in `docs/V13-VERIFICATION.md`.
- Oracle release authorization D322.

## Open loops

- Full 39-file real browsing corpus gate was not rerun to green against v1.3.0. The v1.2.0 release evidence retains its partial 30 of 39 receipts. The corpus driver was adapted to the single-entry picker but not executed across the corpus for this release.
- The 8 mapped device flows (`ac-runner.py run spec`) were not rerun against v1.3.0. Three flow selector lists were updated for the new picker.
- Direct on-device acceptance on the user Tecno Spark 30C remains the next human gate, including the OEM All files access grant flow.
- Live non-seekable Tier 3 streaming provider tests and human sign-off on manually declared acceptance criteria remain open.
- Android WebView behavior was verified on an API 36 emulator. Other OEM WebView implementations are not yet field verified.
