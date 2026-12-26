# Locus Reader — v1.0.0 Release Notes (candidate, not yet published)

**Status:** Stage 9 release notes prepared; **no push, tag, or public release**
has been performed. Human acceptance on a device remains the final gate (D46/D69/D99).

## What it is

Locus Reader is a no-copy Android viewer for EPUB, PDF, CBZ, CBR, TXT/HTML/Markdown
and loose image folders. The file you open stays where it is: sources are opened
read-only through `content://` descriptors, and book bytes are written only to a
disposable `session.db` in `cacheDir`, deleted on close. A metadata-only
`library.db` keyed by full-content SHA-256 remembers progress, CFI/page/offset
locators, bookmarks, highlights, and notes — moving or renaming a file does not
lose your place. (D1–D4, D7, D21, D32, D67)

## Highlights

- Three-tier `SeekableSource` pipeline: direct seekable fd, persistent folder
  grant, and a progressive 4 MB SQLite chunk buffer for non-seekable providers. (D4/D5/D73)
- Configurable session cache cap (default 256 MB) with hash-to-EOF past the cap. (D35/D57)
- Four surfaces only: Picker/Recents, Reader, Settings, and a one-time First-run
  banner; no import, no library folder, no cover grid. (D8/D41)
- Offline by construction: no `INTERNET` permission in any build variant, no
  secrets, metadata excluded from Android Auto Backup. (D27/D28/D31/AC-49)
- Apache-2.0 app code with permissive pinned native dependencies; UnRAR and
  Pdfium notices embedded as `assets/THIRD_PARTY_NOTICES.md`. (D62/D80/D96)

## Verification receipts

| Gate | Receipt |
|---|---|
| Contract | `spec/spec.md` FROZEN revision 18, D1–D163, 0 OPEN, 176 single-claim ACs |
| Spec tools | `verify-spec-outputs.sh` PASS; `spec-diff.py --since 97` PASS |
| Full local sweep | `bash tool/sweep.sh` PASS (7 gates) at Stage 8 polish; current counts 49 Flutter (47 baseline + 2 D163 tests) + 18 JVM tests, 0 analyzer issues, 0 secret hits (121 files scanned); full sweep at rev 18 pending harness |
| Cold review | 6 passes, 43 findings adjudicated, final verdict READY TO FREEZE (`spec/review-findings.md`) |
| Audit swarm | 3 read-only lenses, 34 findings (`spec/audit-findings.md`), `gate-check.py` PASS |
| Design swarm | 2 read-only lenses, 29 findings (`spec/design-findings.md`), `gate-check.py` PASS |
| Signed candidate | `docs/RELEASE-CANDIDATE.md`; SHA-256 `c529c643…`; `apksigner verify` PASS (v2) |
| AC coverage | `ac-runner.py coverage spec` PASS 176/176 (8 flows, 168 manual declarations) |
| Device execution | `ac-runner.py run spec` PASS (8/8 flows) on `Medium_Phone_API_36.1` (768 MiB), plus TXT/CBZ/EPUB/PDF fixture renders captured as numbered `uitap.py shot` receipts (D99; canonical process prose in [BUILD-TIME.md](BUILD-TIME.md)) |

## Visual language (D100–D162)

Platinum-first nostalgic minimalism: dark launch default with midnight-navy chrome (#0B1622), pinstriped navy gradient headers, 2px raised outer bevels and 1px bevel buttons, charcoal reading paper (#161514) separated by #6E8291 border; light Platinum silver/white and sepia bronze-bevel parchment remain toggleable in Reader toolbar and Settings. Four WCAG-AA-safe accent swatches (default ice silver #B9C9D6 dark / #2E4D63 light-sepia body) are configured inside the existing Reading theme area; no seventh Settings area, no ornament behind reading text, 120–180 ms quiet fades, silent taps. Stage 8 polish (D160–D162) unified toolbar-height/inset constants (≥24dp system-bar clearance), 8–12dp button/row gaps, aligned 3×48dp toolbar grid, single bevel per section/notice, equal-width accent tiles, and an airier 16sp/1.55 serif reading face.

## Final spotlessness pass (D163)

Five read-only diagnostic lenses produced 86 findings (`spec/final-diagnosis.md`), all adjudicated and fixed: TalkBack page-turn actions in Reader, single-border bevel chrome, unified 20/18/16/13sp type scale, WCAG-AA switch/header state contrast, square bevel dialogs, UX state gates (reload/re-pick/busy/dismiss), and dead-code/stale-doc cleanup. Verified by `tool/sweep.sh` PASS (7 gates), `ac-runner.py run` PASS 8/8, and numbered shots 18–20.

## Known limitations / open loops

- **168 ACs declared manual:** provider/hardware/instrumentation checks (real
  SD card/cloud streams, external edits, SQLite schema inspection) require a
  human acceptance pass before public release (D50/D99). The initial host-memory
  waiver D98 was superseded once leaked `flutter_tester` processes were killed
  and the AVD ran at 768 MiB.
- **Release APK is unminified:** R8 minification exceeded the 900 s cap on this
  low-memory host; `isMinifyEnabled=false` for the local candidate.
- **Deferred audit findings:** AUDIT-1-16 (locator clamp when `pageCount==-1`),
  SEC-04 (`junrar 8.1.1` → 8.1.2 upgrade), SEC-05 (SHA-pinned CI actions and
  Gradle dependency verification), UX-18 (Settings retry button), V-09 (icon
  fill consistency), V-11 (percentage spacing at large dynamic type).
- **Tokens not metered:** host exposes no per-stage token counter; wall-clock
  build log in `docs/BUILD-TIME.md`.
- **No real cloud/SD-card provider fuzzing** or PDF/EPUB/CBR corpus fuzz testing
  has been performed; validation is unit-tested against generated fixtures.

See [docs/BUILD-TIME.md](BUILD-TIME.md) for the complete stage timeline and
subagent topology.
