# Locus Reader v1.5.2 Release Notes

Locus Reader 1.5.2 is a UI and Recently read polish release. Image folders no longer duplicate in Recently read and keep their reading progress. Horizontal reading pages follow your chosen Dark, Light, or Sepia theme. The Picker back button returns home in one tap, and a full UI review fixes contrast, alignment, spacing, and toolbar issues found on the emulator.

## Fixes in 1.5.2

- **Image folders stay unique and resume correctly.** Opening an image folder from Recently read now reuses a stable folder identity instead of adding another row. Progress and locator are saved directly for folder sessions, and existing duplicate rows are collapsed on upgrade. Reopening also passes the stored format so generic MIME types cannot misidentify a folder.
- **Horizontal reading matches the theme.** CBZ, CBR, PDF, and image-folder pages in Horizontal mode use the active theme page background. Dark shows charcoal, Sepia shows parchment, and Light shows soft off-white. Status bar and navigation bar icons now follow the theme too.
- **Picker back goes home.** The upper-left back button and Android system back return directly to Recently read from Locations, pinned folders, and nested folders. The breadcrumb trail still navigates ancestor folders.
- **Visual polish.** Pinstripe headers cover the status bar inset. Grid tiles share equal height. Disabled controls meet AA contrast. Stale Recently read titles stay readable beside Re-pick file. Bottom gesture inset is applied once. Sort sheet bevels stay visible. The zoom-reset button stays clear of the bottom progress strip. The 120dp Reader toolbar holds its height under large accessibility text. Settings progress, numeric entry dialogs, search labels, accent checks, and card spacing use consistent Locus tokens.
- **Zoomed center tap fixed.** Above 1x zoom, a stationary center tap toggles the Reader toolbar after double-tap arbitration.
- **README preview.** The Screenshots section now shows the locus-features.gif feature preview.
- **Smaller, OEM-compatible APK.** Native libraries are compressed so the universal APK drops from 79.2 MB to 41.9 MB while keeping all three ABIs and the same signing certificate. This avoids parser and download-size failures reported on Tecno HiOS and similar OEM installers.

## Upgrade

- Version: 1.5.2, versionCode 15, package dev.smolfiddle.locusreader.
- Updates v1.5.1 in place with the same pinned D314 signing certificate.
- Requires Android 11 or newer.

## Verification

- Contract: FROZEN revision 50, D1 to D399, 0 OPEN, 1130 acceptance criteria.
- Baseline pin: v1.5.1 commit 486d0d9, revision 48, 1122 ACs, APK SHA-256 c92d33abc355cbe193a657017a341958e54ca61dc18061fb9595fbd43b6e6df0.
- Local sweep: 14 gates PASS, 160 Flutter tests, 49 JVM unit tests, zero analyzer issues, zero secret findings.
- Spec gates: strict new AC verifier PASS, snapshot diff PASS, coverage PASS for 1130 ACs, gate-check PASS for the audit findings.
- Signing gate: versionName 1.5.2, versionCode 15, v1 JAR, v2, v3, pinned certificate 90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea, no INTERNET permission, third-party notices parity.
- Release APK: 41851555 bytes, SHA-256 f95636132073251f20cb512300f9e3d7d682ea6e0dc51356f389366632a53842, 16 KB zip alignment verified, compressed legacy JNI packaging.
- API 36 emulator: installed in place over v1.5.1, v5 migration collapsed the two baseline Pictures rows into one, advancing to page 3 saved 50 percent progress, and two reopens restored page 3 with one row. Verified Dark, Sepia, and Light Horizontal backgrounds, status bar polarity, Picker back to Recently read, equal-height Grid tiles, Sort sheet bevel, zoom-reset clearance, and stationary center tap at 2x zoom. Twelve numbered screenshots with receipts are in the evidence bundle.
- Stock Android 14 (API 34) and Android 16 (API 36) emulators installed the compressed-native-library APK cleanly, with native Pdfium PDF rendering verified on Android 14.
- Emulator and Gradle daemons stopped afterward, with host memory verified.

## Open loops

- Physical Tecno Spark 30C acceptance remains pending.
- The full 39-file real browsing corpus gate was not rerun for v1.5.2. Historical v1.2.0 evidence retains 30 of 39 partial receipts.
- The 8 mapped device flows were not rerun for v1.5.2.
- Live non-seekable Tier 3 streaming provider tests and human acceptance signature remain open.
