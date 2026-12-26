# Locus Reader v1.0.1 Release Notes

## Description

Locus Reader is a no-copy Android viewer for e-books, comics, and image folders. The file you open stays where it is. Sources are opened read-only through content URIs, and book bytes are written only to a disposable session database in cache that is deleted on close. A metadata-only library database keyed by full-content SHA-256 remembers progress, locators, bookmarks, highlights, and notes. Moving or renaming a file does not lose your place.

This v1.0.1 patch fixes APK install parsing on OEM devices such as the Tecno Spark 30C. The v1.0.0 release APK carried only APK Signature Scheme v2. Some vendor installers check META-INF JAR certificate entries before handing the package to Android and reject v2-only APKs with "There was a problem parsing the package". The v1.0.1 APK is signed with v1 JAR plus v2 and v3 APK Signature Schemes using the same signer certificate, so installs work across OEM installers and updates from any future v1.0.0 install remain signature-compatible.

Before installing, verify the file you downloaded. The v1.0.1 APK is 77,550,708 bytes with SHA-256 `862279a27d9d0a2b933e9575631fa4259568df2717d5a61faf823c5ecf849b89`. A truncated download produces the same parse error. If the checksum differs, delete the file and download again over a stable connection.

## What changed in v1.0.1

- Release signing enables v1 JAR, v2, and v3 APK Signature Schemes explicitly in Gradle and verifies all three with `tool/verify-release-signing.sh`.
- Release signing fails fast when signing environment variables are missing, so no silent unsigned release APK can be produced.
- CI enforces the v1, v2, and v3 signing configuration on every push and PR with a fast config check. The full cryptographic APK gate runs locally on the signed release artifact with `tool/verify-release-signing.sh`. No repository secrets are used.
- `tool/secret_audit.py` now catches literal inline signing passwords in CLI flags.
- Version bumped to 1.0.1 with versionCode 3. Third-party notices updated in lockstep.

## Topics

- No-copy architecture. Read-only ParcelFileDescriptor handles, no persistent duplicate, metadata-only permanent database, disposable chunk buffer in cache.
- Three-tier byte pipeline. Direct seekable fd, persistent folder grant, and progressive 4 MB SQLite chunk buffer behind one SeekableSource interface.
- Content-hash identity. SHA-256 keys survive file moves and renames, with transactional backfill, merge, and re-pick recovery.
- P0 formats. EPUB virtual asset WebView, Pdfium JNI shim over libmodpdfium.so, Commons Compress ZIP, Junrar RAR4 and RAR5, progressive text, and in-place image folders.
- Offline privacy. No INTERNET permission in any build variant, no stored secrets, library database excluded from Android Auto Backup, local-only diagnostic log, metadata JSON export.
- Platinum-first nostalgic minimalism. Dark launch default with midnight navy chrome and charcoal reading paper, toggleable light Platinum silver and sepia bronze parchment, four WCAG AA safe accent swatches in Settings, pinstriped headers, single bevel chrome, 16sp airy serif reading, chrome-only bokeh, silent taps.
- Accessibility. TalkBack page-turn and toolbar-reveal actions, labeled controls, 48dp touch targets, dynamic type support, AA text and non-text contrast across all themes and accents.
- Verification. Frozen contract, 181 single-claim acceptance criteria, 49 Flutter tests, 18 JVM tests, 8 device driver flows, numbered screenshot receipts, generated deterministic fixtures, and an 86-finding final spotlessness pass.

## Verification Receipts

| Gate | Receipt |
|---|---|
| Local sweep | `bash tool/sweep.sh` PASS 7 gates, 49 Flutter tests plus 18 JVM tests, 0 analyzer issues, 0 secret findings |
| Signing gate | `bash tool/verify-release-signing.sh` PASS v1 JAR, v2, v3, pinned certificate SHA-256 `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, versionName 1.0.1, versionCode 3, no INTERNET, notices parity |
| Permissions | `aapt dump permissions` lists only `dev.jjjarder.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Third-party notices | SHA-256 `d6b5fd14f2a2db3bba7b0427cd33dec286361182841c0e1f62edf54d8de8a747` in both docs and APK |
| APK SHA-256 | `862279a27d9d0a2b933e9575631fa4259568df2717d5a61faf823c5ecf849b89` |
| Device flows | `ac-runner.py coverage spec` PASS 181 of 181, `ac-runner.py run spec` PASS 8 of 8 flows on `Medium_Phone_API_36.1` against the exact v1.0.1 APK |
| Contract | `spec/spec.md` FROZEN revision 23, D1 to D170, 0 OPEN, 181 ACs |

## Open Loops

- Human install confirmation on the reported Tecno Spark 30C remains an open Stage 9 gate. The root cause is a hypothesis supported by published OEM cases and the v1 JAR signature receipt, not a physical device reproduction on that model.
- 173 acceptance criteria are declared manual and await human sign-off on real SD cards, cloud providers, external edits, SQLite inspection, and accessibility hardware.
- All automated device runs used one Android 36 emulator, not a physical device.
- The APK is unminified because R8 exceeded 900 seconds on the low-memory build host.
- Public release is signed with a locally generated self-signed candidate certificate rather than a Play App Signing identity. No store upload has been performed.
