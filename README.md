# Locus Reader

A no-copy Android viewer for e-books, comics, and image folders: browse local storage or added folders in place, open a book, and read it without copying its bytes. Progress and annotations are keyed to content rather than path. (D1) (D2) (D21) (D23) (D54) (D55) (D316)

Package `dev.jjjarder.locusreader`; Flutter 3.41, Android min API 30. (D15) (D16) (DC-1)
Launches in Dark Platinum with the ice accent; theme and accent token details live in [docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159](docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159). (D100) (D147) (D328)

## Current state

- **Earlier release:** v1.3.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.3.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0).
- **Earlier release:** v1.2.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.2.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.2.0).
- **Current release:** v1.4.1 at [github.com/smolfiddle/LocusReader/releases/tag/v1.4.1](https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.1). Release APK `locus-reader-1.4.1.apk`, versionName 1.4.1, versionCode 8, SHA-256 `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7`, signed with the pinned D314 certificate `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
- **Previous release:** v1.4.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.4.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.0).
- **Contract:** `spec/spec.md` FROZEN revision 39, D1–D354, 0 OPEN, 928 acceptance criteria. (D323) (D334) (D338) (D352) (D353) (D354)
- **Contract hash:** `a4df36edb13eb8528bd5ffbf43887d537c43aec22d12da42735c879b9f2ef29c`.
- **Previous release:** v1.3.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.3.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0).
- **Local verification:** `bash tool/sweep.sh` PASS, `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (928/928 ACs accounted), plus v1.4 Flutter and JVM tests and signing gate PASS on the release APK. See [docs/V14-VERIFICATION.md](docs/V14-VERIFICATION.md).

## What is new in v1.4.1

- **Patch fixes from emulator testing.** Tap mode EPUB vertical drag is now inert, Reading theme tiles keep equal height on narrow screens and large dynamic type, and image-folder recent rows open directly without Re-pick. (D354)
- **Two reading modes.** Tap mode keeps full-page edge taps and horizontal swipes with inert vertical drag. Scroll/Swipe mode adds continuous vertical scrolling for every format, horizontal swipe page/screenful turns, and edge taps. The global mode defaults to Scroll/Swipe, is remembered across launches, and switches from the Reader toolbar and Reader settings sheet. (D323) (D324) (D344)
- **Instant paged turns.** Image-bearing Tap page turns prefetch previous, current, and next decoded pages in a bounded in-memory three-entry cache, swap immediately from cache, follow horizontal drag with a quiet slide, and respect disabled animations. (D325) (D340)
- **EPUB fixes.** The native WebView receives single-finger vertical drags with an eager gesture recognizer, cover pages scroll instead of trapping the reader, Scroll/Swipe keeps continuous chapter append, Tap mode snaps screenfuls, and horizontal swipes advance a screenful in both modes. (D326) (D341)
- **Dark Platinum.** Dark chrome becomes true charcoal `#121212` with the blue pinstripe header, `#161514` page, `#4E667A` progress track, and the same AA tokens. The theme label is Dark Platinum. (D328) (D351)
- **Full-bleed reader and quiet chrome.** Reading content is edge-to-edge with no permanent 24dp inset or reserved toolbar strip. The permanent Page zoom overlay is removed; zoom lives in Reader settings and a 48dp square Reset zoom appears only above 1x. Bokeh is removed from the Picker empty state. (D329) (D327) (D330)
- **Unified square bevel controls.** Every standalone icon control uses the shared 48dp square bevel button (back, Settings gear, folder arrows, pin/unpin X, banner dismiss, log close). Format handlers use square bevel switches with visible ON/OFF; Reading theme uses three equal square bevel tiles; Session cache cap keeps beveled radios; Settings keeps six areas in order with full-width stacked action buttons. (D331) (D332) (D335) (D348)
- **Symmetrical confirm bars.** Confirm/cancel dialogs use a full-width 48dp two-segment bar with red X cancel and green check confirm; informational dialogs use a full-width close bar. (D333) (D342)
- **Pinned folders.** Any folder can be pinned from the file manager. Locations and Settings show one Pinned folders list with real folder names from `pinned_folders` in metadata-only `library.db` v4; pinned grants remain the permission store; unpinning a SAF root revokes access and cascades child shortcuts; metadata export omits pinned folders entirely. Bridge schemas live in [docs/V14-INTERFACES.md](docs/V14-INTERFACES.md). (D334) (D343) (D344) (D345) (D346) (D347)
- **About / privacy revision.** About shows app name, versionName/versionCode, license and notices; Privacy states offline operation, no INTERNET, no telemetry, no copies, optional All files access with SAF fallback, metadata-only DB, in-memory covers, and read-only opens; Diagnostics owns the local log viewer. (D336)
- **Image folders verified.** Direct and SAF image folders keep `Open as image folder` and in-memory first-image covers, with HEIC and HEIF extensions recognized consistently. (D337)

## What was new in v1.3.0

- **Coherent file manager inside Locus.** Picker/Recents has one `Browse files` entry that opens an in-place Platinum file manager: Locations lists Internal storage, mounted removable volumes, and `Pinned folders`, plus `Add folder` and `Allow file access`. Folder views use a tappable breadcrumb, compact rows, folders-first natural sorting, hidden dotfile omission, format and size metadata, and one `Open as image folder` action when a folder contains images. There are no rename, copy, move, delete, share, or create-folder actions. (D316) (D317)
- **Storage access.** Android All files access (`MANAGE_EXTERNAL_STORAGE`) enables direct read-only browsing of Internal storage and SD cards through `"r"`-only descriptors. SAF tree grants remain as `Pinned folders` with `Add folder`, and Settings area 1 keeps `Grant folder access` while adding All files access status with `Manage file access`. No `INTERNET` permission and no book-byte copies. (D316) (D317)
- **EPUB scroll reliability.** Native `epubEvent` callbacks dispatch on the Android main thread, book stylesheet URLs resolve from a trailing-slash base href, style JS is null-root safe, and the initial script report no longer overwrites a restored fine CFI. Tearmoon Empire vol 1 scrolls across chapter boundaries and restores its position after close. (D318)
- **SAF subfolder fix.** Added-folder child enumeration now lists the current document id rather than the tree root, so descending into subfolders works. (D317)

## Screenshots

Captured on `Medium_Phone_API_36.1` from the v1.3 debug build with `uitap.py`:

| Picker and Recents | File manager Locations | File manager folder view |
|---|---|---|
| ![Picker v1.3](docs/images/v13-home.png) | ![Locations v1.3](docs/images/v13-locations.png) | ![Folder v1.3](docs/images/v13-folder.png) |

| Settings area 1 | Reader scroll (Tearmoon) |
|---|---|
| ![Settings v1.3](docs/images/v13-settings.png) | ![Reader v1.3](docs/images/v13-reader.png) |

Earlier screenshots remain in [docs/images](docs/images).

## Index

Normative sources: [spec/spec.md](spec/spec.md) (FROZEN revision 37, D1–D352, 924 ACs, including §3.17 v1.4 reading modes and UI cohesion), [spec/decisions.md](spec/decisions.md), [spec/open-questions.md](spec/open-questions.md), and [spec/review-findings-v14.md](spec/review-findings-v14.md).

Process and verification evidence: [docs/V14-VERIFICATION.md](docs/V14-VERIFICATION.md) (v1.4 receipts), [docs/RELEASE-NOTES-V141.md](docs/RELEASE-NOTES-V141.md) (v1.4.1 notes), [docs/RELEASE-NOTES-V14.md](docs/RELEASE-NOTES-V14.md) (v1.4.0 notes), [docs/V13-VERIFICATION.md](docs/V13-VERIFICATION.md) (v1.3 receipts), [docs/RELEASE-NOTES-V13.md](docs/RELEASE-NOTES-V13.md) (v1.3.0 notes), [docs/RELEASE-NOTES.md](docs/RELEASE-NOTES.md) (current public release notes), [docs/BUILD-TIME.md](docs/BUILD-TIME.md) (historical stage log), [docs/BETA-TEST-REPORT-V1.1.md](docs/BETA-TEST-REPORT-V1.1.md) (historical beta feedback).

Canonical prose and interfaces (single source of truth; D48) (D59):

| Document | Scope |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Byte-source tiers, two databases, surfaces, file manager, visual tokens, MethodChannel contract |
| [docs/FORMATS.md](docs/FORMATS.md) | P0 format matrix, progressive behavior per format, cap limits |
| [docs/PRIVACY.md](docs/PRIVACY.md) | Offline posture, storage access, data retention, user controls |
| [docs/V11-INTERFACES.md](docs/V11-INTERFACES.md) | v1.1 browser, pin, cover, zoom, and EPUB bridge mirror (amended where v1.3 supersedes) |
| [docs/V12-INTERFACES.md](docs/V12-INTERFACES.md) | v1.2 large-payload and view-sync reader contracts |
| [docs/V13-INTERFACES.md](docs/V13-INTERFACES.md) | v1.3 direct storage, Locations, browserChildren envelope, open formatHint, cover handles, and six-event epubEvent set |
| [docs/V14-INTERFACES.md](docs/V14-INTERFACES.md) | v1.4 reading mode, pinned folder, app version, pinned_folders v4 schema, and EPUB view mode methods |
| [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) | License notices (`libmodpdfium.so`) |
| [docs/adr/0004-direct-storage-file-manager.md](docs/adr/0004-direct-storage-file-manager.md) | v1.3 direct-storage file manager and EPUB scroll decisions |
| [docs/adr/0005-v14-reading-modes-and-ui-cohesion.md](docs/adr/0005-v14-reading-modes-and-ui-cohesion.md) | v1.4 reading modes, Dark Platinum, full-bleed layout, square controls, pinned folders, and About/privacy |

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
flutter test && (cd android && ./gradlew testDebugUnitTest --stop)
dart format --output=none --set-exit-if-changed lib test
bash tool/sweep.sh
```

Current receipts: `bash tool/sweep.sh` PASS (14 gates), 109 Flutter tests, 42 JVM tests, `flutter analyze` No issues found, `python3 tool/secret_audit.py` PASS (0 findings), `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (924/924 ACs accounted). v1.3.0 release signing gate receipt remains in [docs/V13-VERIFICATION.md](docs/V13-VERIFICATION.md).

## Open loops

- The full 39-file real browsing corpus gate was not rerun to green for v1.4.1; v1.2.0 evidence retains 30 of 39 partial receipts. (D315) (D322) (D354)
- The 8 mapped device flows (`ac-runner.py run spec`) were not rerun for v1.4.1.
- Physical Tecno Spark 30C acceptance remains pending under the D354 override. API 36 emulator receipts cover the core v1.4.0 flows, the three v1.4.1 fixes, and post-fix mode and recents checks.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open. (D35) (D77) (D82)
- Release signing reads local environment material outside the repo (`~/.locus-signing/signing.env` with backup at `~/Desktop/LocusReader-Signing-Backup/`). (D46) (D314)
