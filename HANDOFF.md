# HANDOFF — Stage 1 FROZEN v1.1 Extension Scope

Lane: `brownfield-extension` (Stage 0/1 complete, implementation NOT started)
Contract: `spec/spec.md` FROZEN revision 27, D1–D224, 0 OPEN, 401 ACs
Contract hash (spec/spec.md): `a404b41f32e55e0b73ed04df5bf621f8a470a9e2ae9d20d9f45da1f5fd1e1c78`
Decision log hash: `b5def03a741e871b6de365888ab7e62d9dda8235bf163c92d10e2002c361fc40`
Pinned baseline: `v1.0.1` (APK `862279a27d9d0a2b933e9575631fa4259568df2717d5a61faf823c5ecf849b89`, v1+v2+v3 signing, green CI).

State: 44 forced-choice questions across 3 rounds reached 100% context completeness (D174–D209, D217–D221). Pre-freeze abstract confirmed (D210). Cold spec review ran 7 passes, a dedicated security/corpus review ran 1 pass, and five orthogonal stress lenses (feasibility, testability, accessibility/UX, privacy/no-copy, data migration) produced 25 blockers and 29 majors, all adjudicated in D211–D224 and recorded in `spec/review-findings-v1.1.md` and `spec/stress-findings-v1.1.md`. Subagent sessions for scoping: 10 (3 diagnosis, 1 cold spec reviewer across 7 passes, 1 security/corpus reviewer, 5 orthogonal stress lenses). Grounded corpus facts in D173 and `tool/corpus-expected.json` (relative names, sizes, SHA-256 only, no user bytes). All 401 ACs mapped in `spec/acceptance-flows.json`. Sweep PASS 7 gates.

Scope highlights: in-app SAF browser as sole internal entry with multiple pinned tree grants in a metadata-only `pinned_grants` table, v2→v3 migration, narrow directory VIEW intent-filter with read-only flag masking; small in-memory left cover thumbnails with no `session.db` or file carve-out; continuous EPUB vertical scroll with locked-down JS bridge, per-chapter virtual assets, fine-grained CFI, XXE-safe DOCTYPE strip-and-reject with fixed named-entity allowlist; native center-tap forwarding channel; interactive scrubber inside the 24dp badge with 48dp hit envelope; 4x pinch zoom with pan-when-zoomed, bounded 4096 px / 16 MP decode, and TalkBack parity; bounded WebP ImageDecoder; session-scoped Pdfium handle; overlay loading indicator; progress and reopen-format fixes; pinned 39-file local corpus gate with 120 s timeout, 512 MB PSS cap, and zero committed media. No-copy invariant, `"r"`-only PFD, `SeekableSource`-only parsers, four surfaces, and AZW3 out of scope remain preserved.

## What's next?

1. Oracle issues the Stage 2 one-shot brief to implement FROZEN revision 27. Do not start implementation until that brief.
2. Stage 2 builds against the pinned v1.0.1 baseline, implementing the §3.14 frozen channel schemas, deterministic fixtures, and mechanical gates under §3.14.18 and §3.14.19.
3. Deferred baseline-only findings (highlight/export semantics P-04, NULL-id CAS and backfill integrity DM-08/09/13, canonical prose A11Y-16/P-07, receipt verifier T-20) are carried to Stage 4 audit, Stage 6b harness, and Stage 9 docs with explicit rationale in `spec/stress-findings-v1.1.md`.
4. Human gates remain: on-device install confirmation on Tecno Spark 30C for v1.0.1, and human acceptance signature on the manually declared v1.1 ACs.
