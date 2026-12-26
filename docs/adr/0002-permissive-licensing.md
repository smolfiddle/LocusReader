# ADR 0002 — Permissive licensing

Status: Accepted (frozen spec rev 18, D1–D163)

## Context

The initial concept named MuPDF for PDF rendering, which is AGPL-3.0 and
incompatible with the intended Apache-2.0 app license. (D19) (D47) (NG-9)
Embedding an AGPL component would impose copyleft obligations on the
distributed application.

## Decision

The app's own source is Apache-2.0. (D47) (D62) (DC-12) Render dependencies
are pinned to permissive coordinates in `android/app/build.gradle.kts`:

- Pdfium via `io.github.oothp:pdfium-android:1.9.5-beta01`
  (BSD-3-Clause/Apache-2.0), consuming `libmodpdfium.so` only through an
  app-owned `FPDF_LoadCustomDocument` JNI shim; MuPDF is superseded.
  (D53) (D80) (D87) (DC-13)
- Apache Commons Compress `1.28.0` (Apache-2.0) for ZIP/CBZ random access.
  (D63) (D80)
- Junrar `8.1.1` (UnRAR license) for RAR4/RAR5 reading, as an explicitly
  noted third-party exception. (D39) (D47) (D62)
- Flutter framework (BSD-3-Clause) for the UI layer. (D15)

License notices are embedded as `assets/THIRD_PARTY_NOTICES.md` in the APK and
mirrored byte-for-byte in `docs/THIRD_PARTY_NOTICES.md`. (D62) (DC-11) (AC-53)
(AC-111)

## Consequences

- Positive: no AGPL-3.0 component is distributed, so the Apache-2.0 app license
  is coherent with its dependencies. (NG-9) (D53)
- Positive: pinned coordinates make notice contents reproducible per build.
  (D80) (DC-13)
- Restriction: the UnRAR notice forbids using Junrar/UnRAR code to develop a
  RAR-compatible archiver or re-create the RAR compression algorithm; this app
  only reads RAR archives, never writes them. (D39) (D62) (D32)
- Trade-off: owning the Pdfium JNI shim avoids `PdfiumCore`'s hard-coded
  `pread` path and keeps PDFs on `SeekableSource`, but carries native
  maintenance responsibility. (D87) (D53)
- Obligation: any dependency or version change requires updating both notice
  copies together. (DC-11)

Canonical notice text: [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
