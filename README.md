# Locus Reader

A no-copy Android viewer for e-books, comics, and image folders: open a document
from any Android provider and read it in place, with progress and annotations
keyed to content rather than path. (D1) (D2) (D21) (D23) (D54) (D55)

Package `dev.jjjarder.locusreader`; Flutter 3.41, Android min API 30. (D15) (D16) (DC-1)

## Index

Normative sources: [spec/spec.md](spec/spec.md) (FROZEN, D1–D95, 124 ACs) and
[spec/decisions.md](spec/decisions.md).

Process evidence: [docs/BUILD-TIME.md](docs/BUILD-TIME.md) and
[evidence/build-times.json](evidence/build-times.json) (wall-clock stage log,
tokens not metered).

Canonical prose (single source of truth, no duplication across documents; D48) (D59):

| Document | Scope |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Byte-source tiers, two databases, progressive buffer, identity/locators, surfaces, MethodChannel contract |
| [docs/FORMATS.md](docs/FORMATS.md) | P0 format matrix, progressive behavior per format, cap limits |
| [docs/PRIVACY.md](docs/PRIVACY.md) | Offline posture, data retention, user controls |
| [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) | License notices; byte-identical to `android/app/src/main/assets/THIRD_PARTY_NOTICES.md` |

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
(D49) (D69)

## Open loops

- Device acceptance evidence (ac-runner AC execution, uitap flows, numbered
  screenshots) and PT-1–PT-5 timing measurements are not yet recorded in this
  lane. (D50) (§8)
- `tool/sweep.sh`, `tool/secret_audit.py`, and `.github/workflows/ci.yml` are
  produced by a separate lane and were not run here; the merged tree is the
  analyzer/test gate.
- No non-seekable (Tier 3) provider has been exercised on a device; the 256 MB
  cap, 5 s beyond-cap wait abort, and 10 s in-cap stall abort remain unverified
  against live streams. (D35) (D77) (D82)
- Archive validation (D33), WebView/Pdfium/Junrar parsing surfaces, and
  accessibility targets (D42) have not been fuzz-tested or audited on hardware;
  the offline and no-secrets posture is declarative, not penetration-tested.
  (D27) (D31)
- Release signing configuration uses the debug keystore until Stage 9. (D46)
