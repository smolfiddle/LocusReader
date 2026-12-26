# Locus Reader v1.0.0 Release Notes

## Description

Locus Reader is a no-copy Android viewer for e-books, comics, and image folders. The file you open stays where it is. Sources are opened read-only through content URIs, and book bytes are written only to a disposable session database in cache that is deleted on close. A metadata-only library database keyed by full-content SHA-256 remembers progress, locators, bookmarks, highlights, and notes. Moving or renaming a file does not lose your place.

This v1.0.0 release is signed locally and tagged `v1.0.0`. No public repository push or store upload has been performed. Human acceptance of the manually declared acceptance criteria remains the final gate.

## Topics

- No-copy architecture. Read-only ParcelFileDescriptor handles, no persistent duplicate, metadata-only permanent database, disposable chunk buffer in cache.
- Three-tier byte pipeline. Direct seekable fd, persistent folder grant, and progressive 4 MB SQLite chunk buffer behind one SeekableSource interface.
- Content-hash identity. SHA-256 keys survive file moves and renames, with transactional backfill, merge, and re-pick recovery.
- P0 formats. EPUB virtual asset WebView, Pdfium JNI shim over libmodpdfium.so, Commons Compress ZIP, Junrar RAR4 and RAR5, progressive text, and in-place image folders.
- Offline privacy. No INTERNET permission in any build variant, no stored secrets, library database excluded from Android Auto Backup, local-only diagnostic log, metadata JSON export.
- Platinum-first nostalgic minimalism. Dark launch default with midnight navy chrome and charcoal reading paper, toggleable light Platinum silver and sepia bronze parchment, four WCAG AA safe accent swatches in Settings, pinstriped headers, single bevel chrome, 16sp airy serif reading, chrome-only bokeh, silent taps.
- Accessibility. TalkBack page-turn and toolbar-reveal actions, labeled controls, 48dp touch targets, dynamic type support, AA text and non-text contrast across all themes and accents.
- Verification. Frozen contract, 176 single-claim acceptance criteria, 49 Flutter tests, 18 JVM tests, 8 device driver flows, numbered screenshot receipts, generated deterministic fixtures, and an 86-finding final spotlessness pass.

## Verification Receipts

| Gate | Receipt |
|---|---|
| Contract | `spec/spec.md` FROZEN revision 18, D1 to D163, 0 OPEN, 176 single-claim ACs |
| Spec tools | `verify-spec-outputs.sh` PASS, `spec-diff.py` PASS, 0 failures |
| Full local sweep | `bash tool/sweep.sh` PASS, 7 gates, 49 Flutter plus 18 JVM tests, 0 analyzer issues, 0 secret findings |
| Cold spec review | 6 passes, 43 findings adjudicated, verdict READY TO FREEZE |
| Audit swarm | 3 lenses, 34 findings, `gate-check.py` PASS |
| Design swarm | 2 lenses, 29 findings, `gate-check.py` PASS |
| Final diagnosis | 5 lenses, 86 findings closed in `spec/final-diagnosis.md` |
| AC coverage | `ac-runner.py coverage spec` PASS, 176 of 176 mapped |
| Device execution | `ac-runner.py run spec` PASS, 8 of 8 flows on Medium_Phone_API_36.1 at 768 MiB |
| Signed artifact | `app-release.apk`, APK Signature Scheme v2, no INTERNET permission, notices parity verified |
| Evidence bundle | `docs/BUILD-TIME.md`, `docs/RELEASE-CANDIDATE.md`, numbered `uitap.py shot` receipts 01 to 20, `spec/acceptance-flows.json` |

## Known Limitations and Open Loops

- 168 acceptance criteria are declared manual. They require real SD card or cloud providers, external file edits, SQLite inspection, or instrumentation on a device. They await human sign-off before any public distribution.
- The release APK is unminified. R8 minification exceeded the 900 second cap on this low-memory host, so `isMinifyEnabled=false` for the local candidate.
- Deferred audit and design findings are recorded with rationale in `spec/audit-findings.md` and `spec/design-findings.md`. They include the junrar 8.1.2 upgrade, SHA-pinned CI actions, and minor icon and spacing details.
- Token spend was not metered. The host exposes no per-stage token counter. Wall-clock timings are in `docs/BUILD-TIME.md`.
- No fuzz testing of the PDF, EPUB, or CBR parsers against untrusted corpora has been performed beyond generated fixtures and bounded validation.

See `docs/BUILD-TIME.md` for the stage timeline and subagent topology.
