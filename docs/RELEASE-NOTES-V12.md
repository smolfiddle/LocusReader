# Locus Reader 1.2.0 Release Notes (candidate draft)

Locus Reader 1.2.0 rebuilds the reading engine behind a unified `ReadingModel` over `SeekableSource`. The interface and visual language are unchanged. The reader now handles real light novel EPUBs, comics, PDFs, and image folders in place with no copies.

## Reading engine

- Unified `ReadingModel` with format adapters emitting lazy ordered reading spans over `SeekableSource` for EPUB, PDF, CBZ, CBR, text, and image folders.
- EPUB chapters stay sanitized XHTML in memory, preserving in-book CSS, fonts, inline styles, and SVG covers.
- One XXE-safe XML pipeline for `container.xml`, OPF, NCX, nav XHTML, and spine XHTML. Standalone DOCTYPE prologs are stripped in a 64 KiB linear scan, internal subsets and entity declarations fail closed, and the exact 253-name HTML4 plus XML `apos` entity table is mapped before the fail-closed re-scan.
- Per-document virtual asset resolution with a case-insensitive normalized ZIP index, document-relative `../` hrefs, OPF cover metadata detection, and no disk cache.
- Correct chapter ordinal propagation into the EPUB WebView, active-section scroll fractions, exact raw-itemref fine CFIs with five-digit ticks, and position restore that survives close and reopen.
- Continuous chapter append with one shared stylesheet, one shared bridge script, a 300 px sentinel, and a serialized append queue. Internal chapter links and fragments stay inside the themed document.
- WebView trust boundary hardened with CSP nonce for the injected bridge only, escaped base URLs, filtered link attributes, cached trusted-origin checks, and `blockNetworkLoads=true`.
- Binder-safe transport. Chapter HTML above 768 KiB is read directly from `SeekableSource` through the virtual asset resolver, and oversized rendered bitmaps are downscaled within the 768 KiB raw cap.
- Live view-scoped theme and serif typography updates without reloading the chapter. In-chapter literal CJK-safe search, persisted per-chapter bookmarks, and illustration-scoped 4x zoom inside existing Reader sheets.
- PDF opens await Tier-3 EOF, propagate open failures, render RGBA directly with reverse byte order, synchronize per-session operations, and require exact block reads.
- CBR reads through a custom Junrar `Volume` over `SeekableSource` with cached headers. CBZ and folder pages use `ComicInfo.xml` precedence and natural numeric ordering, explicit `ENTRY_TOO_LARGE` errors, subsampled folder decoding, and per-session handle reuse.
- Tier-3 magic sniffing waits for the first chunk or EOF, supports ZIP64 EPUB detection, and uses an initial-connect timeout before the 10 s stall clock.

## Invariants preserved

- Absolute no-copy, `"r"`-only `ParcelFileDescriptor`, `SeekableSource`-only parsers, metadata-only `library.db`, and no `INTERNET` permission.
- Four surfaces, dark launch default with light and sepia, configurable AA-safe accent swatches, ≥48dp targets, quiet 150 ms fades, and v1+v2+v3 signing with the pinned certificate.

## Acceptance

- Contract: `spec/spec.md` FROZEN revision 32, D1–D312, 0 OPEN, 576 single-claim acceptance criteria.
- Cold spec review closed with VERDICT READY TO FREEZE in `spec/review-findings-v12.md`.
- Correctness and security audit findings in `spec/audit-findings-v12.md`, design findings in `spec/design-findings-v12.md`.
- Real corpus browsing across all 39 files with numbered screenshots, persisted `library.db` locator and progress receipts, PSS and clean logcat checks, and deep first, middle, last passes on representative light novels, manga, and PDFs.

## Open loops

- Human sign-off on manually declared acceptance criteria remains outstanding.
- On-device confirmation on Tecno Spark 30C remains outstanding.
- Android WebView JS is verified on API 36 emulator. Other OEM WebView implementations are not yet field verified.
- Search match scrolling uses `window.find` and illustration zoom uses a two-finger gesture inside the WebView. Both await broader physical-device confirmation.
