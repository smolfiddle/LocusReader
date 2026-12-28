<img src="docs/images/locus-logo.png" alt="Locus Reader logo" width="112" align="right">

# Locus Reader

A no-copy Android viewer for e-books, comics, and image folders: browse local storage or added folders in place, open a book, and read it without copying its bytes. Progress and annotations are keyed to content rather than path. (D1) (D2) (D21) (D23) (D54) (D55) (D316)

Package `dev.smolfiddle.locusreader`; Flutter 3.41, Android min API 30. (D15) (D16) (DC-1) (D378)
Launches in Dark with the ice accent; theme and accent token details live in [docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159](docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159). (D100) (D147) (D328)

## Current state

- **Current release:** v1.4.5 at [github.com/smolfiddle/LocusReader/releases/tag/v1.4.5](https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.5). Release APK `locus-reader-1.4.5.apk`, versionName 1.4.5, versionCode 12, 79021576 bytes, SHA-256 `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48`, signed with the pinned D314 certificate `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
- **Previous releases:** v1.4.4, v1.4.3, v1.4.2, v1.4.1, v1.4.0, v1.3.0, and v1.2.0 at their matching GitHub release tags.
- **Contract:** `spec/spec.md` FROZEN revision 44, D1–D380, 0 OPEN, 1032 acceptance criteria. (D323) (D334) (D338) (D352) (D353) (D354) (D355) (D361) (D362) (D364) (D370) (D371) (D376) (D377) (D378) (D379) (D380)
- **Contract hash:** `92d01696ed9c5627a6da64f4339cc3e1da48936d149f8de88f99ef4abf1e5ce9`.
- **Local verification:** `bash tool/sweep.sh` PASS (14 gates), `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (1032/1032 ACs accounted), 137 Flutter tests, 46 JVM tests, and signing gate PASS on the v1.4.5 release APK. See [docs/V14-VERIFICATION.md](docs/V14-VERIFICATION.md).

## What is new in v1.4.5

- **Maintenance fixes.** Android package identifier moved to `dev.smolfiddle.locusreader` with matching license notice, tooling, and documentation updates. There are no changes to reading, library, file access, or storage behavior. Because the application ID changed, v1.4.5 installs alongside v1.4.4 instead of updating it in place. (D378) (D379)

## What was new in v1.4.4

- **Clear recent books on home.** When recents exist, Picker home shows a full-width Clear recent books action below Recently read with the same confirm/cancel dialog and copy as Settings. Cancel keeps recents and covers, confirm clears entries and in-memory covers, the action is hidden on the empty home, and Settings keeps its existing clear action. (D372)
- **Hidden reading progress.** The bottom progress scrubber appears only while the Reader toolbar is visible. While the toolbar is hidden, the scrubber is absent from paint, semantics, and pointer handling, and text/list bottom padding returns to gesture inset plus 16dp. The transient loading progress bar remains removed. (D373)
- **Final Platinum logo.** The supplied transparent RGBA Platinum L logo with navy pinstripe edge inlay and ice-blue dot is bundled at `assets/logo.png` and `docs/images/locus-logo.png`, and replaces the default Flutter launcher icon at mdpi through xxxhdpi. (D374)
- **Reliable Recently read covers.** Archive and EPUB cover decoders run inline on the plugin worker with a 384 px bounded target under the 2048 px ceiling, avoiding nested per-call executors and single-slot rejection. The Flutter cover envelope is 5000 ms with up to two retry attempts on transient failure, so CBZ and EPUB covers load reliably on slow devices. (D375)

## What was new in v1.4.3

- **Reliable Vertical image scrolling.** Vertical continuous image formats use one in-flight priority page request with a two-page preload window, protected visible entries, stale response discard, and no tight retry loop while keeping the spinner placeholder. (D369)
- **White Horizontal image pages.** Horizontal mode CBZ, CBR, PDF, and image folders use a white reading page background so page changes and letterboxing stay white instead of charcoal black. (D369)
- **Pinned folders home bar.** Picker home has a full-width Pinned folders button bar under Browse files that opens the pinned folders list. Locations omits the duplicate pinned section while Settings area 1 keeps management. (D364)
- **Return to exact folder.** Picker stays mounted offstage so closing a book returns to the folder or pinned folder view you opened it from for the session. App relaunch starts at home. (D365)
- **Live typography and side padding.** Serif text size 10 to 48, line spacing 1.0 to 2.4, and text side padding 16 to 48dp default 24dp update live with steppers and numeric entry, persist globally, and apply to EPUB, TXT, HTML, and Markdown while images stay full-bleed. (D366)
- **Unified reading mode selector.** The toolbar mode button opens the same labeled square bevel Horizontal and Vertical selector used in Reader settings. (D367)
- **Bottom progress with restored actions.** Progress moved to a slim bottom scrubber with Table of contents, Bookmark, and Highlight and note restored to the top toolbar and the transient loading progress bar removed. v1.4.4 hides the scrubber while the toolbar is hidden under D373. (D368)

## What was new in v1.4.2

- **Horizontal and Vertical modes.** Tap and Scroll/Swipe became Horizontal and Vertical with legacy preference migration, natural vertical scroll direction, and touch-slop tap protection. (D355)
- **Instant page swaps.** All horizontal page slide animations were removed. (D356)
- **Reliable Recently read and CBZ covers.** Close ordering, grant persistence, visible Re-pick for inaccessible rows, cover envelope retry, archive cleanup, and direct-storage CBZ reopen across relaunch. (D358)
- **Exact reading position restore.** Close, back, and pause flush progress for paged, EPUB fine CFI, and continuous `@fraction` restore. (D359)
- **Dark.** Theme name simplified to Dark everywhere with unchanged charcoal tokens. (D360)

## What was new in v1.4.1

- **Patch fixes from emulator testing.** Horizontal-mode EPUB vertical drag is inert, Reading theme tiles keep equal height on narrow screens and large dynamic type, and image-folder recent rows open directly without Re-pick. (D354)

## What was new in v1.4.0

- **Two reading modes.** Reader has Horizontal and Vertical modes with the global mode persisted and switchable from the Reader toolbar and Reader settings sheet. (D323) (D324) (D344) (D355)
- **Instant paged turns.** Image-bearing Horizontal page turns prefetch previous, current, and next decoded pages in a bounded in-memory three-entry cache and swap immediately from cache. (D325) (D340)
- **EPUB fixes.** The native WebView receives single-finger vertical drags with an eager gesture recognizer, cover pages scroll instead of trapping the reader, Vertical keeps continuous chapter append, and horizontal swipes advance a screenful in both modes. (D326) (D341)
- **Dark.** Dark chrome uses true charcoal #121212 with the blue pinstripe header, #161514 page, #4E667A progress track, and the same AA tokens. (D328) (D351) (D360)
- **Full-bleed reader and quiet chrome.** Reading content is edge-to-edge with no permanent 24dp inset or reserved toolbar strip. The permanent Page zoom overlay is removed and bokeh is removed from the Picker empty state. (D329) (D327) (D330)
- **Unified square bevel controls.** Every standalone icon control uses the shared 48dp square bevel button. Format handlers use square bevel switches with visible ON/OFF, Reading theme uses three equal square bevel tiles, and Settings keeps six areas in order with full-width stacked action buttons. (D331) (D332) (D335) (D348)
- **Symmetrical confirm bars.** Confirm/cancel dialogs use a full-width 48dp two-segment bar with red X cancel and green check confirm. Informational dialogs use a full-width close bar. (D333) (D342)
- **Pinned folders.** Any folder can be pinned from the file manager. Locations and Settings show one Pinned folders list with real folder names from pinned_folders in metadata-only library.db v4, and metadata export omits pinned folders. (D334) (D343) (D344) (D345) (D346) (D347)
- **About / privacy revision.** About shows app name, versionName/versionCode, license and notices, Privacy states offline facts, and Diagnostics owns the local log viewer. (D336)
- **Image folders verified.** Direct and SAF image folders keep Open as image folder and in-memory first-image covers, with HEIC and HEIF extensions recognized consistently. (D337)

## What was new in v1.3.0

- **Coherent file manager inside Locus.** Picker/Recents has one `Browse files` entry that opens an in-place Platinum file manager: Locations lists Internal storage, mounted removable volumes, and `Pinned folders`, plus `Add folder` and `Allow file access`. Folder views use a tappable breadcrumb, compact rows, folders-first natural sorting, hidden dotfile omission, format and size metadata, and one `Open as image folder` action when a folder contains images. There are no rename, copy, move, delete, share, or create-folder actions. (D316) (D317)
- **Storage access.** Android All files access (`MANAGE_EXTERNAL_STORAGE`) enables direct read-only browsing of Internal storage and SD cards through `"r"`-only descriptors. SAF tree grants remain as `Pinned folders` with `Add folder`, and Settings area 1 keeps `Grant folder access` while adding All files access status with `Manage file access`. No `INTERNET` permission and no book-byte copies. (D316) (D317)
- **EPUB scroll reliability.** Native `epubEvent` callbacks dispatch on the Android main thread, book stylesheet URLs resolve from a trailing-slash base href, style JS is null-root safe, and the initial script report no longer overwrites a restored fine CFI. Tearmoon Empire vol 1 scrolls across chapter boundaries and restores its position after close. (D318)
- **SAF subfolder fix.** Added-folder child enumeration now lists the current document id rather than the tree root, so descending into subfolders works. (D317)

## Screenshots

Captured on `Medium_Phone_API_36.1` from the v1.4.4 debug build with `uitap.py` and resized for docs:

| Picker home with covers and Clear recent books | File manager Locations | File manager folder view |
|---|---|---|
| ![Picker home v1.4.4](docs/images/v14-home.png) | ![Locations v1.4.4](docs/images/v14-locations.png) | ![Folder v1.4.4](docs/images/v14-folder.png) |

| Reader with toolbar and progress scrubber | Reader settings | Settings |
|---|---|---|
| ![Reader toolbar v1.4.4](docs/images/v14-reader-toolbar.png) | ![Reader settings v1.4.4](docs/images/v14-reader-settings.png) | ![Settings v1.4.4](docs/images/v14-settings.png) |

The Reader hides the progress scrubber while the toolbar is hidden. Earlier screenshots remain in [docs/images](docs/images).

## Index

Normative sources: [spec/spec.md](spec/spec.md) (FROZEN revision 44, D1–D380, 1032 ACs, including §3.17 v1.4 reading modes and UI cohesion), [spec/decisions.md](spec/decisions.md), [spec/open-questions.md](spec/open-questions.md), and [spec/review-findings-v14.md](spec/review-findings-v14.md).

Process and verification evidence: [docs/V14-VERIFICATION.md](docs/V14-VERIFICATION.md) (v1.4 receipts), [docs/RELEASE-NOTES-V145.md](docs/RELEASE-NOTES-V145.md) (v1.4.5 notes), [docs/RELEASE-NOTES-V144.md](docs/RELEASE-NOTES-V144.md) (v1.4.4 notes), [docs/RELEASE-NOTES-V143.md](docs/RELEASE-NOTES-V143.md) (v1.4.3 notes), [docs/RELEASE-NOTES-V142.md](docs/RELEASE-NOTES-V142.md) (v1.4.2 notes), [docs/RELEASE-NOTES-V141.md](docs/RELEASE-NOTES-V141.md) (v1.4.1 notes), [docs/RELEASE-NOTES-V14.md](docs/RELEASE-NOTES-V14.md) (v1.4.0 notes), [docs/V13-VERIFICATION.md](docs/V13-VERIFICATION.md) (v1.3 receipts), [docs/RELEASE-NOTES-V13.md](docs/RELEASE-NOTES-V13.md) (v1.3.0 notes), [docs/RELEASE-NOTES.md](docs/RELEASE-NOTES.md) (current public release notes), [docs/BUILD-TIME.md](docs/BUILD-TIME.md) (historical stage log), [docs/BETA-TEST-REPORT-V1.1.md](docs/BETA-TEST-REPORT-V1.1.md) (historical beta feedback).

Canonical prose and interfaces (single source of truth; D48) (D59):

| Document | Scope |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Byte-source tiers, two databases, surfaces, file manager, visual tokens, MethodChannel contract |
| [docs/FORMATS.md](docs/FORMATS.md) | P0 format matrix, progressive behavior per format, cap limits, cover decoding |
| [docs/PRIVACY.md](docs/PRIVACY.md) | Offline posture, storage access, data retention, user controls |
| [docs/V11-INTERFACES.md](docs/V11-INTERFACES.md) | v1.1 browser, pin, cover, zoom, and EPUB bridge mirror (amended where v1.3 supersedes) |
| [docs/V12-INTERFACES.md](docs/V12-INTERFACES.md) | v1.2 large-payload and view-sync reader contracts |
| [docs/V13-INTERFACES.md](docs/V13-INTERFACES.md) | v1.3 direct storage, Locations, browserChildren envelope, open formatHint, cover handles, and six-event epubEvent set |
| [docs/V14-INTERFACES.md](docs/V14-INTERFACES.md) | v1.4 reading mode, pinned folder, app version, pinned_folders v4 schema, EPUB view mode methods, and v1.4.4 internal cover and UI notes |
| [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) | License notices (`libmodpdfium.so`) |
| [docs/adr/0004-direct-storage-file-manager.md](docs/adr/0004-direct-storage-file-manager.md) | v1.3 direct-storage file manager and EPUB scroll decisions |
| [docs/adr/0005-v14-reading-modes-and-ui-cohesion.md](docs/adr/0005-v14-reading-modes-and-ui-cohesion.md) | v1.4 reading modes, Dark, full-bleed layout, square controls, pinned folders, About/privacy, and v1.4.4 polish |

Feature documentation mirrors `lib/features/` 1:1 (D59) (AC-78):
[picker_recent](docs/features/picker_recent/README.md),
[reader](docs/features/reader/README.md),
[settings](docs/features/settings/README.md),
[first_run](docs/features/first_run/README.md).

## Build

Requires Flutter 3.41 and Android SDK with API 30 or newer. (D15) (D16)

```sh
flutter pub get
flutter build apk --debug
```

Release builds are locally signed APKs with SHA-256 checksums; no signing material is committed and public release is a Stage 9 human gate. (D46) (D49)

## Test

```sh
flutter analyze
flutter test && (cd android && ./gradlew testDebugUnitTest && ./gradlew --stop)
dart format --output=none --set-exit-if-changed lib test
bash tool/sweep.sh
```

Current receipts: `bash tool/sweep.sh` PASS (14 gates), 137 Flutter tests, 46 JVM tests, `flutter analyze` No issues found, `python3 tool/secret_audit.py` PASS (0 findings), `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (1032/1032 ACs accounted), and v1.4.5 signing gate PASS on the release APK.

## Open loops

- The full 39-file real browsing corpus gate was not rerun for v1.4.5; v1.2.0 evidence retains 30 of 39 partial receipts. (D315) (D322) (D370) (D376) (D379)
- The 8 mapped device flows (`ac-runner.py run spec`) were not rerun for v1.4.5.
- Physical Tecno Spark 30C acceptance remains pending under the D370/D376/D379 override. API 36 emulator receipts cover earlier v1.4.0 through v1.4.3 flows, v1.4.4 home covers, Clear recent books cancel and confirm, empty home, hidden and visible progress scrubber, refreshed screenshots, launcher asset checks, and the v1.4.5 package install and launch smoke test.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open. (D35) (D77) (D82)
- Release signing reads local environment material outside the repo (`~/.locus-signing/signing.env` with backup at `~/Desktop/LocusReader-Signing-Backup/`). (D46) (D314)
