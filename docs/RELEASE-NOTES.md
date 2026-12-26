# Locus Reader v1.1.0 Release Notes

## Description

Locus Reader is a no-copy Android viewer for e-books, comics, and image folders. The file you open stays where it is. Sources are opened read-only through content URIs, and book bytes are written only to a disposable session database in cache that is deleted on close. A metadata-only library database keyed by full-content SHA-256 remembers progress, locators, bookmarks, highlights, and notes. Moving or renaming a file does not lose your place.

This v1.1.0 release fixes real-world reading failures on light novel EPUBs, WebP CBZ manga, and large PDFs, and replaces the system file picker with a single in-app SAF browser with pinned read-only folders. Dark mode remains the launch default with light and sepia toggleable and a configurable AA-safe accent swatch. Published at https://github.com/smolfiddle/LocusReader/releases/tag/v1.1.0. Human acceptance of the manually declared acceptance criteria remains the final quality gate.

## What changed in v1.1.0

- In-app SAF browser as the sole internal entry point, with multiple pinned read-only folders stored in a metadata-only `pinned_grants` table inside `library.db` and excluded from Auto Backup.
- Narrow directory `VIEW` intent-filter so external file managers such as Material Files offer Locus in "Open With" for folders.
- Small in-memory cover thumbnails on Recently read rows, decoded on demand with a bounded size and 250 ms deadline, never persisted to disk or `library.db`.
- Continuous vertical EPUB scroll across spine items with per-chapter virtual asset base URLs, fine-grained CFI progress, XXE-safe standalone DOCTYPE stripping with a fixed XHTML named-entity allowlist, native center-tap forwarding, and a locked-down JavaScript scroll bridge with `Cache-Control: no-store` and WebView cache deletion on close.
- Bounded `ImageDecoder` for WebP, JPEG, and PNG pages in CBZ, CBR, image folders, and covers, with a 2048 px normal ceiling and 4096 px / 16 MP zoom ceiling.
- Session-scoped Pdfium document handle with per-handle failure capture and a 4096 px / 16 MP raster budget.
- 4x pinch zoom for CBZ, PDF, and image folders with pan-when-zoomed arbitration, double-tap and button reset, TalkBack zoom and pan actions, and TalkBack slider semantics on the interactive scrubber inside the framed progress badge.
- Fixed-size page viewport with an overlay loading indicator to eliminate page-turn flicker, plus fixed Tier 3 progress preservation, stored-format and magic-sniffing reopen recovery, and `GRANT_MISSING` classification.
- Explicit gesture arbitration, 48dp bevel recovery buttons with no tap sounds, AA-safe disabled and scrubber shades, and adjustable serif typography forwarded to the EPUB WebView.

## Topics

- No-copy architecture. Read-only ParcelFileDescriptor handles, no persistent duplicate, metadata-only permanent database, disposable chunk buffer in cache.
- Three-tier byte pipeline. Direct seekable fd, persistent folder grant, and progressive 4 MB SQLite chunk buffer behind one SeekableSource interface.
- Content-hash identity. SHA-256 keys survive file moves and renames, with transactional backfill, merge, and re-pick recovery.
- P0 formats. EPUB virtual asset WebView, Pdfium JNI shim over libmodpdfium.so, Commons Compress ZIP, Junrar RAR4 and RAR5, progressive text, and in-place image folders. AZW3 remains out of scope.
- Offline privacy. No INTERNET permission in any build variant, no stored secrets, library database excluded from Android Auto Backup, redacted in-memory diagnostic log, metadata JSON export.
- Platinum-first nostalgic minimalism. Dark launch default with midnight navy chrome and charcoal reading paper, toggleable light Platinum silver and sepia bronze parchment, four WCAG AA safe accent swatches in Settings, pinstriped headers, single bevel chrome, 16sp airy serif reading, chrome-only bokeh, silent taps.
- Accessibility. TalkBack page-turn, toolbar-reveal, zoom, pan, and slider actions, labeled controls, 48dp touch targets, dynamic type support, AA text and non-text contrast across all themes and accents.
- Verification. Frozen contract, 401 single-claim acceptance criteria, deterministic generated fixtures, mechanical no-copy, no-media, grants, receipt, and corpus gates, and a 39-file local corpus regression run.

## Verification Receipts

| Gate | Receipt |
|---|---|
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 72 Flutter tests plus 26 JVM tests, 0 analyzer issues, 0 secret findings |
| Signing gate | `EXPECTED_VERSION=1.1.0 EXPECTED_CODE=4 bash tool/verify-release-signing.sh` PASS v1 JAR, v2, v3, pinned certificate SHA-256 `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, no INTERNET, notices parity |
| Permissions | `aapt dump permissions` lists only `dev.jjjarder.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing schemes | v1 JAR, v2, and v3 APK Signature Scheme with `--min-sdk-version 23` |
| Device driver | `ac-runner.py coverage spec` PASS 401 of 401, `ac-runner.py run spec` PASS 8 of 8 flows on `Medium_Phone_API_36.1` against the v1.1.0 release candidate |
| Corpus gate | `tool/corpus_gate.py` PASS 39 of 39 files under explicit `LOCUS_CORPUS_ROOT`, 0 failures, 120 s timeout, 512 MB PSS cap, unchanged source SHA-256, zero crash or OOM |
| Contract | `spec/spec.md` FROZEN revision 30, D1 to D227, 401 ACs, 0 OPEN |
| APK SHA-256 | `93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f` |

## Open Loops

- 393 acceptance criteria are declared manual and await human sign-off on real SD cards, cloud providers, external edits, SQLite inspection, and accessibility hardware.
- All automated device runs used one Android 36 emulator, not a physical device.
- Token and API cost metering was unavailable on the build host.
- The APK is unminified because R8 exceeded 900 seconds on the low-memory build host.
- Public release is signed with a locally generated self-signed candidate certificate rather than a Play App Signing identity. No store upload has been performed.
