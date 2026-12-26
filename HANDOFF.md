# HANDOFF — Stage 1 FROZEN v1.1 Extension Scope

Lane: `brownfield-extension` (Stage 0/1 complete, implementation NOT started)
Contract: `spec/spec.md` FROZEN revision 25, D1–D216, 0 OPEN, 275 ACs
Contract hash (spec/spec.md): pending post-commit hash
Decision log hash: pending post-commit hash
Pinned baseline: `v1.0.1` (APK `862279a27d9d0a2b933e9575631fa4259568df2717d5a61faf823c5ecf849b89`, v1+v2+v3 signing, green CI).

State: 39 forced-choice questions across 2 rounds reached 100% context completeness (D174–D209). Pre-freeze abstract confirmed (D210). Cold spec review ran 4 passes and security/corpus review ran 1 pass, closing 6 blockers, 6 majors, 4 minors from pass 1, 3 blockers and 4 majors from pass 2, 1 blocker and 2 majors from pass 3, and 3 minors from pass 4 (D211–D216). Grounded corpus facts in D173 and `evidence/corpus-manifest.json` outside the repo. All 275 ACs mapped in `spec/acceptance-flows.json`.

Scope highlights: in-app SAF browser as sole internal entry with multiple pinned tree grants in a metadata-only table and narrow directory VIEW intent-filter; small in-memory left cover thumbnails; continuous EPUB vertical scroll with per-chapter virtual assets and reject/strip/re-scan XXE-safe DTD handling; native center-tap forwarding; interactive scrubber; 4x pinch zoom with pan-when-zoomed and TalkBack parity; bounded WebP ImageDecoder; session-scoped Pdfium document; overlay loading indicator; progress and reopen-format fixes; full 39-file local corpus gate with zero committed media. No-copy invariant, `"r"`-only PFD, `SeekableSource`-only parsers, four surfaces, and AZW3 out of scope remain preserved.

## What's next?

1. Oracle issues the Stage 2 one-shot brief to implement FROZEN revision 25. Do not start implementation until that brief.
2. Stage 2 builds against the pinned v1.0.1 baseline using the corpus gate defined in §3.13.2 and AC-268.
3. Human gates remain: on-device install confirmation on Tecno Spark 30C for v1.0.1, and human acceptance signature on the 255 manually declared v1.1 ACs plus the 173 v1.0.1 manual ACs.
