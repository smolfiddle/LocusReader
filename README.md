# Locus Reader

A no-copy Android viewer for e-books, comics, and image folders: browse local storage or added folders in place, open a book, and read it without copying its bytes. Progress and annotations are keyed to content rather than path. (D1) (D2) (D21) (D23) (D54) (D55) (D316)

Package `dev.jjjarder.locusreader`; Flutter 3.41, Android min API 30. (D15) (D16) (DC-1)
Launches in dark mode with the ice accent; theme and accent token details live in [docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159](docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159). (D100) (D147)

## Current state

- **Current release:** v1.3.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.3.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0).
- **Previous release:** v1.2.0 at [github.com/smolfiddle/LocusReader/releases/tag/v1.2.0](https://github.com/smolfiddle/LocusReader/releases/tag/v1.2.0).
- **Contract:** `spec/spec.md` FROZEN revision 36, D1–D322, 0 OPEN, 698 acceptance criteria. (D316) (D317) (D318) (D322)
- **Contract hash:** `516ca2d6c37ae1ff58298b05731fc158e288cb3c5099b2318e42ff5eac0d85b5`.
- **Release APK:** `locus-reader-1.3.0.apk`, versionName 1.3.0, versionCode 6, signed with v1, v2, and v3 schemes under the pinned D314 certificate `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`. SHA-256 is in `../release/v1.3.0/SHA256SUMS`.
- **Local verification:** 14-gate sweep PASS (94 Flutter tests, 40 JVM unit tests, zero analyzer issues, zero secret findings), spec verifiers PASS, 698 of 698 ACs accounted, signing gate PASS, and API 36 emulator receipts for direct and SAF file browsing, Tearmoon EPUB scroll, and progress restore.

## What is new in v1.3.0

- **Coherent file manager inside Locus.** Picker/Recents has one `Browse files` entry that opens an in-place Platinum file manager: Locations lists Internal storage, mounted removable volumes, and `Added folders`, plus `Add folder` and `Allow file access`. Folder views use a tappable breadcrumb, compact rows, folders-first natural sorting, hidden dotfile omission, format and size metadata, and one `Open as image folder` action when a folder contains images. There are no rename, copy, move, delete, share, or create-folder actions. (D316) (D317)
- **Storage access.** Android All files access (`MANAGE_EXTERNAL_STORAGE`) enables direct read-only browsing of Internal storage and SD cards through `"r"`-only descriptors. SAF tree grants remain as `Added folders` with `Add folder`, and Settings area 1 keeps `Grant folder access` while adding All files access status with `Manage file access`. No `INTERNET` permission and no book-byte copies. (D316) (D317)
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

Normative sources: [spec/spec.md](spec/spec.md) (FROZEN revision 36, D1–D322, 698 ACs, including §3.16 v1.3 file manager and EPUB scroll reliability), [spec/decisions.md](spec/decisions.md), [spec/open-questions.md](spec/open-questions.md), and [spec/review-findings-v13.md](spec/review-findings-v13.md).

Process and verification evidence: [docs/V13-VERIFICATION.md](docs/V13-VERIFICATION.md) (v1.3 receipts), [docs/RELEASE-NOTES-V13.md](docs/RELEASE-NOTES-V13.md) (v1.3.0 notes), [docs/RELEASE-NOTES.md](docs/RELEASE-NOTES.md) (current release notes), [docs/BUILD-TIME.md](docs/BUILD-TIME.md) (historical stage log), [docs/BETA-TEST-REPORT-V1.1.md](docs/BETA-TEST-REPORT-V1.1.md) (historical beta feedback).

Canonical prose and interfaces (single source of truth; D48) (D59):

| Document | Scope |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Byte-source tiers, two databases, surfaces, file manager, visual tokens, MethodChannel contract |
| [docs/FORMATS.md](docs/FORMATS.md) | P0 format matrix, progressive behavior per format, cap limits |
| [docs/PRIVACY.md](docs/PRIVACY.md) | Offline posture, storage access, data retention, user controls |
| [docs/V11-INTERFACES.md](docs/V11-INTERFACES.md) | v1.1 browser, pin, cover, zoom, and EPUB bridge mirror (amended where v1.3 supersedes) |
| [docs/V12-INTERFACES.md](docs/V12-INTERFACES.md) | v1.2 large-payload and view-sync reader contracts |
| [docs/V13-INTERFACES.md](docs/V13-INTERFACES.md) | v1.3 direct storage, Locations, browserChildren envelope, open formatHint, cover handles, and six-event epubEvent set |
| [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) | License notices (`libmodpdfium.so`) |
| [docs/adr/0004-direct-storage-file-manager.md](docs/adr/0004-direct-storage-file-manager.md) | v1.3 direct-storage file manager and EPUB scroll decisions |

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

Current receipts: `bash tool/sweep.sh` PASS (14 gates), 94 Flutter tests, 40 JVM unit tests, `flutter analyze` No issues found, `python3 tool/secret_audit.py` PASS (0 findings), `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage spec` PASS (698/698 ACs accounted), `EXPECTED_VERSION=1.3.0 EXPECTED_CODE=6 bash tool/verify-release-signing.sh` PASS. Detailed receipts are in [docs/V13-VERIFICATION.md](docs/V13-VERIFICATION.md).

## Open loops

- The full 39-file real browsing corpus gate was not rerun to green for v1.3.0; v1.2.0 shipped with 30 of 39 partial receipts. The corpus driver was adapted to the v1.3 picker but not executed across the corpus. (D315) (D322)
- The 8 mapped device flows (`ac-runner.py run spec`) were not rerun for v1.3.0; three flow selector lists were updated for the single-entry picker.
- Direct on-device acceptance on the Oracle Tecno Spark 30C remains pending, including OEM All files access grant behavior.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open. (D35) (D77) (D82)
- Release signing reads local environment material outside the repo (`~/.locus-signing/signing.env` with backup at `~/Desktop/LocusReader-Signing-Backup/`). (D46) (D314)
