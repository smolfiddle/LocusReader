<p align="center">
  <img src="docs/images/locus-logo.png" alt="Locus Reader logo" width="128">
</p>

<h1 align="center">Locus Reader</h1>

<p align="center"><strong>Read e-books, comics, and image folders in place. No copies. No accounts. No telemetry.</strong></p>

<p align="center">
  <a href="https://github.com/smolfiddle/LocusReader/actions/workflows/ci.yml"><img alt="CI status" src="https://github.com/smolfiddle/LocusReader/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/smolfiddle/LocusReader/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/smolfiddle/LocusReader"></a>
  <img alt="Android 11 or newer" src="https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white">
  <a href="LICENSE"><img alt="License: Apache 2.0" src="https://img.shields.io/badge/License-Apache%202.0-blue.svg"></a>
</p>

Locus Reader is a calm, offline Android reader for **EPUB, PDF, CBZ, CBR, TXT, HTML, Markdown, and image folders**. It opens local files and added folders directly with read-only access, never copies your books, and keeps reading progress, bookmarks, highlights, and notes in a local metadata-only database. There is no account, no telemetry, and no `INTERNET` permission.

## Screenshots

| Picker home | File manager List view | File manager Grid view |
|---|---|---|
| ![Picker home in Light theme](docs/images/v15-home.png) | ![File manager List view with view and sort controls](docs/images/v15-files-list.png) | ![File manager Grid view](docs/images/v15-files-grid.png) |

| Reader text | Reader toolbar | Settings theme |
|---|---|---|
| ![Reader text with top spacing](docs/images/v15-reader.png) | ![Reader toolbar and progress scrubber](docs/images/v15-reader-toolbar.png) | ![Settings in Light retro Platinum theme](docs/images/v15-settings.png) |

## Features

- **Read in place, without copies.** Browse internal storage, SD cards, or added SAF folders read-only. Book bytes never leave their source; non-seekable streams use a temporary session cache that is deleted when the book closes. Progress and annotations are tied to file content, so moved or renamed books can be relinked with **Re-pick file**.
- **Formats for everyday reading.** Open EPUB, PDF, CBZ, CBR, TXT, HTML, Markdown, and loose image folders, including HEIC and HEIF images.
- **Two reading modes.** Switch between Horizontal full-page reading with instant page turns and Vertical continuous scrolling from the Reader toolbar or Reader settings. Your mode is remembered across books.
- **Resume exactly.** Restore pages, EPUB scroll positions, text offsets, and continuous-list positions. Progress is saved on close, back, pause, and app backgrounding.
- **Bookmarks, highlights, and notes.** Keep annotations attached to the right book and location without creating a cloud library.
- **Organize without importing.** Use the built-in file manager with breadcrumb navigation, List and Grid views, sorting by Name, Type, Size, or Last Modified, Ascending or Descending direction, and a Folder First toggle. View and sort choices persist across launches. It stays read-only: there are no rename, copy, move, delete, or create-folder actions.
- **Recent books, with covers and cleanup.** See recent books with in-memory cover thumbnails on the home screen. Recently read is enabled by default and can be turned off in Settings to hide the home list and stop recording new entries while preserving existing history. Clear recent books is available on the home screen when Recently read is enabled or history exists, and in Settings.
- **Quiet, readable design.** Retro Platinum Light is the default, with Dark and Sepia themes and four AA-safe accent color schemes. Reading text starts below the status bar with comfortable top spacing while image formats stay full-bleed. Adjustable serif text size, line spacing, and side padding work with a progress scrubber that appears only with the Reader toolbar.
- **Accessible controls.** 48dp touch targets, TalkBack labels, semantic slider actions, and layouts tested with large dynamic type.
- **Local-only privacy.** No `INTERNET` permission, no analytics, metadata-only local storage, and an in-memory diagnostic log.

## Install and use

1. Download the latest APK from [Releases](https://github.com/smolfiddle/LocusReader/releases/latest).
2. Install it on **Android 11 or newer** (API 30+).
3. Open Locus Reader and tap **Browse files and folders**.
4. To browse internal storage directly, follow **Allow file access** and enable **All files access** for Locus Reader. Alternatively, use **Add folder** to grant a read-only folder through the system folder picker.
5. Tap a book, comic, or image folder to start reading. You can also use Android's **Open with** action from a file manager.

The current release is **v1.5.1** (`dev.smolfiddle.locusreader`, versionCode 14). It updates v1.5.0 in place and installs alongside v1.4.4 because the application ID changed in v1.4.5. Each release publishes an APK and a SHA-256 checksum on its release page.

## Supported formats

| Format | Extensions | Notes |
|---|---|---|
| EPUB | `.epub` | WebView rendering, continuous vertical chapters, Horizontal screenful turns, fine-grained CFI position restore |
| PDF | `.pdf` | Bundled PDFium engine, page-index restore, zoom up to 4x |
| CBZ | `.cbz` | Direct archive reading with bounded memory and page prefetch |
| CBR | `.cbr` | RAR4 and RAR5 archives |
| Text | `.txt`, `.html`, `.htm`, `.md` | Progressive text rendering with adjustable serif typography |
| Image folders | Any folder containing images | Direct or SAF folder access, natural filename ordering, `ComicInfo.xml` ordering support, HEIC and HEIF |

**Not supported:** MOBI, AZW3, FB2, DJVU, DOCX, ODT, RTF, and DRM-protected files. (Image folders and P0 formats are listed above.)

## Build from source

### Requirements

- Flutter 3.41.x (Dart SDK 3.11.5 or newer)
- JDK 17
- Android SDK with API 36 build tools (minimum Android API 30)

### Build

```sh
flutter pub get
flutter build apk --debug
```

Release builds require local signing values in the environment (`LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`). Signing material is never committed to the repository. Build and verify a local release APK with:

```sh
flutter build apk --release
bash tool/verify-release-signing.sh build/app/outputs/flutter-apk/app-release.apk
```

### Test and verify

```sh
flutter analyze
flutter test
(cd android && ./gradlew testDebugUnitTest && ./gradlew --stop)
dart format --output=none --set-exit-if-changed lib test
bash tool/sweep.sh
```

`bash tool/sweep.sh` runs the full 14-gate verification sweep, covering formatting, analysis, Flutter tests, JVM tests, secret scanning, specification checks, fixtures, and gate selftests.

Current verification: 14-gate sweep PASS, 154 Flutter tests, 48 JVM tests, clean analyzer and secret audit, and signing gate PASS on the v1.5.1 release APK. See [verification status](docs/V14-VERIFICATION.md).

## Project layout

```text
lib/        Flutter UI: picker_recent, reader, settings, first_run
android/    Kotlin/Android platform layer and native PDFium shim
test/       Flutter widget and unit tests
docs/       Architecture, formats, privacy, interfaces, ADRs, verification, release notes
spec/       Normative specification, decisions, and acceptance flows
tool/       Verification sweep, audits, fixtures, and release checks
```

## Documentation

| Document | What it covers |
|---|---|
| [Architecture](docs/ARCHITECTURE.md) | Byte-source tiers, local databases, surfaces, file manager, visual tokens, and MethodChannel contract |
| [Formats](docs/FORMATS.md) | Supported formats, rendering behavior, progressive loading, and cache limits |
| [Privacy](docs/PRIVACY.md) | Offline posture, storage access, data retention, and user controls |
| [Third-party notices](docs/THIRD_PARTY_NOTICES.md) | License notices for the app and bundled third-party components |
| [Verification status](docs/V14-VERIFICATION.md) | Automated test receipts and API 36 emulator checks |
| [Release notes](docs/RELEASE-NOTES.md) | Current release notes and release history |

**Architecture decisions:** [ADR 0001: No-copy architecture](docs/adr/0001-no-copy-architecture.md) · [ADR 0002: Permissive licensing](docs/adr/0002-permissive-licensing.md) · [ADR 0003: Tier selection and caps](docs/adr/0003-tier-selection-and-caps.md) · [ADR 0004: Direct-storage file manager](docs/adr/0004-direct-storage-file-manager.md) · [ADR 0005: v1.4 reading modes and UI cohesion](docs/adr/0005-v14-reading-modes-and-ui-cohesion.md)

**Specification and interfaces:** [Normative specification](spec/spec.md) · [Decisions](spec/decisions.md) · [Open questions](spec/open-questions.md) · [v1.4 review findings](spec/review-findings-v14.md) · [v1.1 interfaces](docs/V11-INTERFACES.md) · [v1.2 interfaces](docs/V12-INTERFACES.md) · [v1.3 interfaces](docs/V13-INTERFACES.md) · [v1.4 interfaces](docs/V14-INTERFACES.md) · [v1.5 interfaces](docs/V15-INTERFACES.md)

**Feature documentation:** [Picker and Recents](docs/features/picker_recent/README.md) · [Reader](docs/features/reader/README.md) · [Settings](docs/features/settings/README.md) · [First run](docs/features/first_run/README.md)

**Release history:** [v1.5.1](docs/RELEASE-NOTES-V151.md) · [v1.5.0](docs/RELEASE-NOTES-V150.md) · [v1.4.5](docs/RELEASE-NOTES-V145.md) · [v1.4.4](docs/RELEASE-NOTES-V144.md) · [v1.4.3](docs/RELEASE-NOTES-V143.md) · [v1.4.2](docs/RELEASE-NOTES-V142.md) · [v1.4.1](docs/RELEASE-NOTES-V141.md) · [v1.4.0](docs/RELEASE-NOTES-V14.md) · [v1.3.0](docs/RELEASE-NOTES-V13.md) · [v1.3 verification](docs/V13-VERIFICATION.md) · [Build-time log](docs/BUILD-TIME.md) · [v1.1 beta report](docs/BETA-TEST-REPORT-V1.1.md)

## Project status and limitations

Locus Reader is actively maintained by [@smolfiddle](https://github.com/smolfiddle). Automated checks and emulator receipts are tracked in the linked verification documents. Known open items:

- Physical Tecno Spark 30C device testing is still pending.
- The full 39-file corpus check and the 8 mapped device flows were not rerun for v1.5.1.
- Live Tier 3 streaming-provider tests and final manual acceptance remain open.

## Contributing and support

Found a bug or have a question? [Open an issue](https://github.com/smolfiddle/LocusReader/issues). Pull requests are welcome: please discuss larger changes in an issue first, keep changes focused, and run `bash tool/sweep.sh` before submitting.

## License

Locus Reader is licensed under [Apache License 2.0](LICENSE). Third-party component licenses, including the UnRAR notice for Junrar, are listed in [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md).
