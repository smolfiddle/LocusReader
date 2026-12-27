# Locus Reader v1.2.0 Release Notes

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
- PDF JNI bridge repaired. The native entry points are public static methods so release and debug builds resolve the same names, page measurement uses `FPDF_LoadPage` with width and height queries, and each document keeps its file-access context alive until close.
- CBR reads through a custom Junrar `Volume` over `SeekableSource` with cached headers. CBZ and folder pages use `ComicInfo.xml` precedence and natural numeric ordering, explicit `ENTRY_TOO_LARGE` errors, subsampled folder decoding, and per-session handle reuse.
- Tier-3 magic sniffing waits for the first chunk or EOF, supports ZIP64 EPUB detection, and uses an initial-connect timeout before the 10 s stall clock.

## Invariants preserved

- Absolute no-copy, `"r"`-only `ParcelFileDescriptor`, `SeekableSource`-only parsers, metadata-only `library.db`, and no `INTERNET` permission.
- Four surfaces, dark launch default with light and sepia, configurable AA-safe accent swatches, ≥48dp targets, quiet 150 ms fades, and v1+v2+v3 signing with the pinned certificate.

## Signing identity change

- v1.2.0 is signed with a new release certificate (SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`) after the v1.0 to v1.1 candidate keystore was lost with ephemeral storage (D314). The keystore and password backup now live outside the repository.
- Android cannot upgrade v1.1.0 in place under a different signing key. Uninstall v1.1.0 before installing v1.2.0.

## Acceptance

- Contract: `spec/spec.md` FROZEN revision 34, D1–D315, 0 OPEN, 576 single-claim acceptance criteria.
- Cold spec review closed with VERDICT READY TO FREEZE in `spec/review-findings-v12.md`.
- Correctness and security audit findings in `spec/audit-findings-v12.md`, design findings in `spec/design-findings-v12.md`.
- Local sweep: `bash tool/sweep.sh` PASS 14 gates, including 86 Flutter tests, zero analyzer issues, secret audit, spec verifiers, fixture gates, and gate selftests.
- Signing gate: `EXPECTED_VERSION=1.2.0 EXPECTED_CODE=5 bash tool/verify-release-signing.sh` PASS for v1 JAR, v2, v3, pinned certificate `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, no `INTERNET` permission, and third-party notices parity.
- Oracle override D315: public release of v1.2.0 was directed for direct phone testing before the 39-file emulator corpus rerun and the 8 device flows were completed against this build. The incomplete emulator run and the human phone acceptance remain open loops and are listed below.

## Open loops

- Full 39-file real browsing corpus gate was not rerun to green against this build before release. The interrupted emulator run recorded 30 of 39 receipts and exposed emulator timing and harness readiness issues that were being fixed when the Oracle directed release. The fixes for PDF JNI loading, PDF page measurement, and corpus driver stability are included in this build.
- The 8 mapped device flows (`ac-runner.py run spec`) were not rerun against this build after the signing identity change.
- Human sign-off on manually declared acceptance criteria remains outstanding.
- Direct on-device testing on the user Tecno Spark 30C is the next gate and is the reason the Oracle directed this release.
- Android WebView JS was verified on an API 36 emulator. Other OEM WebView implementations are not yet field verified.
- Search match scrolling uses `window.find` and illustration zoom uses a two-finger gesture inside the WebView. Both await broader physical-device confirmation.
