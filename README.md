# Locus Reader

A no-copy Android viewer for e-books, comics, and image folders: open a document
from any Android provider and read it in place, with progress and annotations
keyed to content rather than path. (D1) (D2) (D21) (D23) (D54) (D55)

Package `dev.jjjarder.locusreader`; Flutter 3.41, Android min API 30. (D15) (D16) (DC-1)
Launches in dark mode with the ice accent; theme and accent token details live
in [docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159](docs/ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159). (D100) (D147)

## Screenshots

Captured on `Medium_Phone_API_36.1` from the v1.0.1 release build with `uitap.py`:

| Picker and Recents | Settings and accent swatches | Reader |
|---|---|---|
| ![Picker dark default](docs/images/01-picker.png) | ![Settings reading theme](docs/images/02-settings.png) | ![Reader toolbar and page](docs/images/03-reader.png) |

Light and sepia theme receipts plus the full numbered shot series live in the
[Stage 9 evidence bundle](https://github.com/smolfiddle/LocusReader/releases/tag/v1.0.1).

## Index

Normative sources: [spec/spec.md](spec/spec.md) (FROZEN revision 27, D1–D224,
401 ACs, including the §3.12 visual refresh and §3.13–§3.14 v1.1 extension) and
[spec/decisions.md](spec/decisions.md) (amendments).

Process evidence: [docs/BUILD-TIME.md](docs/BUILD-TIME.md) (wall-clock stage
log, tokens not metered; local companion `evidence/build-times.json` is
gitignored); [docs/RELEASE-CANDIDATE.md](docs/RELEASE-CANDIDATE.md)
(Stage 6 signed APK, checksum, permissions, notices parity);
[docs/RELEASE-NOTES.md](docs/RELEASE-NOTES.md) (published v1.0.1 notes and open loops);
[docs/BETA-TEST-REPORT.md](docs/BETA-TEST-REPORT.md) (v1.0.0 TAM beta tester feedback);
[docs/BETA-TEST-REPORT-V1.1.md](docs/BETA-TEST-REPORT-V1.1.md) (comprehensive v1.1 extension beta tester feedback).

Canonical prose (single source of truth, no duplication across documents; D48) (D59):

| Document | Scope |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Byte-source tiers, two databases, progressive buffer, identity/locators, surfaces, visual tokens and appearance state, MethodChannel contract |
| [docs/FORMATS.md](docs/FORMATS.md) | P0 format matrix, progressive behavior per format, cap limits |
| [docs/PRIVACY.md](docs/PRIVACY.md) | Offline posture, data retention, user controls |
| [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) | License notices (`libmodpdfium.so`); APK asset copy is harness-owned and parity is pending its `libpdfium.so` → `libmodpdfium.so` update |

Architecture decision records: [0001 no-copy architecture](docs/adr/0001-no-copy-architecture.md),
[0002 permissive licensing](docs/adr/0002-permissive-licensing.md),
[0003 tier selection and caps](docs/adr/0003-tier-selection-and-caps.md).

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

Release builds are locally signed APKs with SHA-256 checksums; no signing
material is committed and public release is a Stage 9 human gate. (D46) (D49)

## Test

```sh
flutter analyze
flutter test && (cd android && ./gradlew testDebugUnitTest --stop)
dart format --output=none --set-exit-if-changed lib test
bash tool/sweep.sh
```

`tool/sweep.sh` runs analyze, tests, and the secret audit locally;
`.github/workflows/ci.yml` runs the same gates on push/PR without publishing.
(D49) (D69) Current receipts: `python3 tool/secret_audit.py` PASS (121 files
scanned via `git ls-files`, including `spec/`, 0 findings), `flutter analyze`
No issues found!, `flutter test` PASS (49/49; 47 baseline + 2 D163 tests), 18 JVM unit tests. Stage 2–8
historical sweep receipts are recorded in
[docs/BUILD-TIME.md](docs/BUILD-TIME.md).

## Open loops

- Appearance preferences persist on the platform via `readingTheme`/
  `setReadingTheme` and `accent`/`setAccent` on `locus/bridge` (D100) (D147).
  A full `tool/sweep.sh` and device re-acceptance against FROZEN rev 18 remain
  pending harness integration after the Stage 8 fix lanes land. (D162) (D163)
- Device acceptance evidence (ac-runner AC execution, uitap flows, numbered
  screenshots) and PT-1–PT-5 timing measurements are not yet recorded in this
  lane. (D50) (§8)
- No non-seekable (Tier 3) provider has been exercised on a device; the 256 MB
  cap, 5 s beyond-cap wait abort, and 10 s in-cap stall abort remain unverified
  against live streams. (D35) (D77) (D82)
- Archive validation (D33), WebView/Pdfium/Junrar parsing surfaces, and
  accessibility targets (D42) have not been fuzz-tested or audited on hardware;
  the offline and no-secrets posture is declarative, not penetration-tested.
  (D27) (D31)
- Release signing reads local environment material (`LOCUS_KEYSTORE`,
  `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, `LOCUS_KEY_PASSWORD`); no signing
  material is committed, and public release is a Stage 9 human gate. (D46)
