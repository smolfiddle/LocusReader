# v1.1 Five-Lens Stress Review Ledger (D222)

Non-normative record of five fresh read-only subagents over FROZEN revision 25.

| Lens | Session | Blockers | Majors | Minors |
|---|---|---|---|---|
| Feasibility and architecture | `ses_d4e9d99cbffdydmzYuZTX1kAw0` | F-01..F-06 (6) | F-07..F-19 (13) | F-20 (1) |
| Testability and gates | `ses_d4e9d99caffeRBAzsbylMI2kUQ` | T-01..T-08 (8) | T-09..T-18 (10) | T-19..T-20 (2) |
| Accessibility and UX | `ses_d4e9d99c8ffeat0CrG89UzJmS0` | A11Y-01..A11Y-07 (7) | A11Y-08..A11Y-15 (8) | A11Y-16 (1) |
| Privacy and no-copy | `ses_d4e9d99b8ffe4wt6GEmjB75MAY` | P-01..P-04 (4) | P-05..P-07 (3) | P-08 (1) |
| Data migration and integrity | `ses_d4e9d99b6ffeVmCBth4TTXfJkE` | DM-01..DM-03, DM-05..DM-06, DM-08, DM-10..DM-11 (9) | DM-04, DM-07, DM-09, DM-12..DM-13 (5) | 0 |

## Finding ID to normative mapping

| Finding IDs | Normative counterpart or deferral |
|---|---|
| F-01, F-02 | §3.14.1, §3.14.2, AC-276..AC-285 |
| F-03, F-06, F-19 | §3.13.3, §3.14.4, §3.14.11, AC-303..AC-306, AC-379 |
| F-04 | §3.13.17, §3.14.3, AC-287..AC-289 |
| F-05 | §3.13.19, §3.14.12, AC-319..AC-329 |
| T-01, T-02, T-18 | §3.13.2, §3.14.18, AC-382..AC-398 |
| T-03, T-04, T-07, T-08, T-20 | §3.14.19, AC-399..AC-401; T-20 deferred to Stage 6b `tool/verify-receipt.py` |
| T-05, T-06, T-09..T-17 | §3.14.14..§3.14.17, AC-345..AC-378 |
| A11Y-01..A11Y-07 | §3.14.16, §3.14.17, AC-345..AC-378, D221 |
| A11Y-08..A11Y-15 | §3.14.14..§3.14.17, AC-345..AC-378 |
| A11Y-16, P-07 | Deferred documentation deliverables for Stage 2 and Stage 9 |
| P-01, P-02, P-03, P-05, P-06, P-08 | §3.13.6, §3.13.9, §3.14.1, §3.14.6, §3.14.8, §3.14.9 |
| P-04 | Deferred baseline G-6/D26/AC-39 highlight semantics, Stage 4 security audit |
| DM-01..DM-03, DM-04, DM-05, DM-06, DM-10, DM-11, DM-12 | §3.14.7, §3.14.10, §3.14.11 |
| DM-08, DM-09, DM-13 | Deferred baseline integrity defects, Stage 4 correctness audit |

## Oracle forced choices (D217-D221)

F-01 → D217 locked-down JS bridge. F-04 → D218 in-memory XHTML named-entity map. F-03 → D219 trees plus one-off grants. F-05 → D220 raise Pdfium shim to 4096 px / 16 MP. A11Y-07 → D221 fix baseline header glyph contrast in v1.1.

## Dispositions applied in §3.14 and AC-276..AC-351

- **Architectural freezes:** §5.1 channel schema, EPUB JS↔native bridge (3.14.1/3.14.2), XHTML entity map (3.14.3), tree plus one-off grants (3.14.4), reopen precedence (3.14.5), read-only intent flag masking (3.14.6), v2→v3 pinned-grants migration (3.14.7), Tier 3 deferred progress state machine and serialized aliases (3.14.10), fine-grained CFI and atomic (progress, CFI) snapshots with LRU rollback (3.14.11), session-scoped PdfiumSession with 16 MP shim (3.14.12), cover selection and cache bypass (3.14.13), zoom lifecycle (3.14.14), browser enumeration projection and in-place body (3.14.15), explicit gesture arbitration (3.14.20).
- **No-copy and privacy:** WebView `Cache-Control: no-store`, cache disabling and deletion on close (3.14.1), cover bytes memory-only with no `session.db` carve-out (§3.13.6, AC-207), diagnostic log redaction and in-memory ring buffer (3.14.9), all-domain backup exclusions (3.14.8), read-only flag masking and explicit confirmation (3.14.6), personal host path removed from §3.13.2 and replaced by `tool/corpus-expected.json` (T-01/P-08).
- **Accessibility and UX:** browser semantics, 48dp targets, AA disabled shades, browser empty/loading/error states and recovery copy (3.14.16), TalkBack zoom level, bounds, pan actions, reset path, scrubber valueText and step actions, paused auto-hide (3.14.17), header glyph contrast via `LocusHeaderScope` (D221), decorative cover semantics (3.14.20).
- **Testability and gates:** format-specific corpus PASS predicates (3.14.18), committed gate scripts and deterministic fixtures, mechanical ACs barred from `manual` (3.14.19), per-AC reason regeneration in `spec/acceptance-flows.json` (T-19), HANDOFF AC-268 → AC-270 correction.

## Deferred with rationale (not v1.1 contract changes)

- **P-04** `annotations.highlight` and metadata JSON export: baseline G-6/D26/AC-39 explicitly require persisting highlights and AC-54 metadata export. Changing this would alter frozen core behavior outside the v1.1 request. Carried to Stage 4 security audit with AC-1/AC-51 as the independent no-copy gate.
- **DM-08, DM-09, DM-13** NULL-id re-pick CAS, multi-query read transactions, and backfill `id IS NULL` assertion: baseline integrity defects independent of v1.1 features. Carried to Stage 4 correctness audit with AC-91/AC-117/AC-121 as independent gates.
- **A11Y-16, P-07** canonical prose updates to `docs/PRIVACY.md`, feature READMEs, and v1.1 release notes: documentation deliverables for Stage 2 and Stage 9, not contract changes.
- **T-20** `tool/verify-receipt.py` step-receipt and screenshot variance validation: Stage 6b harness deliverable bound by AC-399..AC-401 and §3.14.19.

FROZEN revision 27, D1–D224, 401 ACs, 0 OPEN. D222 AC range corrected append-only by D224.
