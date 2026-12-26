# v1.2 Reader Architecture — Cold Spec Review Ledger (non-normative)

Reviewer: fresh cold subagent session `ses_d4da49dd1ffe8tYgsvqs45r9r3`, four disposition rounds over REVIEW revision 32. No conversation context from the Scribe.

## Round 1 — 8 blockers, 7 majors, 3 minors, 2 nits

| id | severity | where | finding | resolution |
|---|---|---|---|---|
| F-01 | blocker | §3.15.12, AC-432/433/317/435 | Fine-CFI formula invalid for ordinal 0 and conflates linear ordinal with raw itemref step | D303 pins `/6/<2*(rawItemrefIndex+1)>[id]!/2[c<linearOrdinal>:f<ticks>]` plus linear=no-at-0 unit test |
| F-02 | blocker | §3.14.3, §3.15.5/6, §3.13.17, AC-286..288/414..418 | Wrong supersession pointer and contradicting OPF/NCX strictness | D304 unifies one XXE-safe pipeline for all XML documents; pointer corrected to §3.15.5 |
| F-03 | blocker | §3.15.29, AC-467..470 | "All 39 files" predicates contradict format-specific rules and AZW3 | D298/§3.15.29 split predicates by format |
| F-04 | blocker | acceptance-flows.json AC-402..475 | 74 new ACs mapped to 6-step UI stub flows, fabricating evidence | Stub flows deleted, new ACs declared manual with honest reasons (D306) |
| F-05 | blocker | §3.15.30, D301, AC-382..401, gate-receipts.py | 20 mechanical ACs pre-declared flow before real gate receipts | D306 defers D301 conversion; gate fields and manual kind preserved |
| F-06 | blocker | §3.10.3, §3.15.31, D230/231/234/237/255/256/285/288/300/302 | 10 amendment decisions uncited; spec-diff FAIL | §0 non-normative process note plus normative citations; spec-diff PASS |
| F-07 | blocker | D91, 23 compound ACs | Compound ACs violate single-claim rule | Split into 148 single-claim ACs, then further split in round 2 and 3 |
| F-08 | blocker | D255 vs AC-231/§3.13.12/§3.15.27 | EPUB illustration zoom conflicts with whole-page EPUB zoom ban | D307 supersedes D255 with illustration-scoped 4x zoom and gesture arbitration |
| F-09 | major | §5.1, V11-INTERFACES.md | v1.1 channel schemas lacked ordinal-aware loadHtml, Binder-safe transport, view-scoped theme/typography | D309 creates docs/V12-INTERFACES.md frozen schema mirror |
| F-10 | major | §3.14.18 | Wrong pointer to §3.15.25 | Corrected to §3.15.29 |
| F-11 | major | §3.15.31, AC-475, HANDOFF/AGENTS, gate-receipts.py | Baseline not pinned to paths/hashes; stale handoff; receipt revision pinned to 27 | GitHub Release download plus SHA-256 command, 8 flow filenames, build/corpus-gate-verdict.json hashes, refresh docs, FROZEN_REVISION=32 |
| F-12 | major | §3.15.14, AC-437, D281 | Load-race rule mis-cited to CBZ/CBR handle caching | D308 records latest-wins pending index and epoch |
| F-13 | major | §3.15.5, AC-415/416/287, D240 | "~252 named entities" not enumerable; AC-287 still seven-name | D305 pins tool/xhtml-entities.json; AC-287 retired inline |
| F-14 | major | §3.15.13 vs §3.4.2/§3.13.15/§3.14.10 | Omitted Tier 3 pre-hash deferral and monotonic conflict rule | §3.15.13 qualified explicitly |
| F-15 | major | spec.md header vs decisions.md/D302 | Count mismatch and D302 claiming FROZEN while REVIEW | Synced to 302 and REVIEW |
| F-16 | minor | §3.15.15 | Shared-buffer mechanism and Base64 threshold unpinned | ashmem/texture mechanism and threshold pinned |
| F-17 | minor | §3.15.22, D280 | ENTRY_TOO_LARGE extended to folder children | Restricted to archive entries; folder subsampling separate |
| F-18 | nit | AC-444 | Mis-cited D275 | D263/D281/D194 attribution corrected |
| F-19 | nit | §3.15.23, D257 | ComicInfo.xml vs numeric order precedence undefined | ComicInfo.xml overrides when parseable |
| F-20 | nit | §3.15.18 vs §3.13.9/AC-218 | LRU wording drift | Aligned to 4 MB HTML with assets on demand |

## Round 2 — 3 blockers, 5 majors, 1 minor, 2 nits

| id | severity | where | finding | resolution |
|---|---|---|---|---|
| N-01 | blocker | AC-399, §3.14.19, D306, gate-receipts.py | AC-399 and §3.14.19 forbade `manual` while D306 required it | Inline retirement on AC-399 and §3.14.19; tool prose/labels realigned |
| N-02 | blocker | §3.15.5/6, AC-433/436, D305, xhtml-entities.json | `&apos;` required but absent from 252-name table | D310 amends table to 252 HTML4 plus XML apos (253 total) |
| N-03 | blocker | D91, 8 residual compound ACs | Remaining conjunctions and enumerations | Fully split into single-claim ACs through AC-576 |
| N-04 | major | D218, D258, D270 vs D303/304/298 | Stale contradictory decision text | D310 append-only supersession notes following D19→D53 precedent |
| N-05 | major | §3.15.15, AC-477, V12-INTERFACES.md | 900 KiB raw Base64-inflates to 1200 KiB over Binder limit | D311 sets 768 KiB raw Base64-safe threshold, 900 KiB non-Base64 control cap |
| N-06 | major | §3.10.2, §3.15.5/7/8/11 | Missing ACs for bounded error code, PI stripping, denominator and clamp | Single-claim ACs added |
| N-07 | major | §3.15.13, AC-469, D281 | Tier 3 conflict rule mis-cited to D281 | Corrected to D190/D222 |
| N-08 | major | §3.15.31, HANDOFF | Pinned paths absent from working tree | GitHub Release download command, 8 named flows, committed build/corpus-gate-verdict.json |
| N-09 | minor | V12-INTERFACES.md | Normativity ambiguous | Labeled frozen normative schema mirror |
| N-10 | nit | AC-287 | Missing inline retirement marker | Added supersession reference |
| N-11 | nit | §3.13.9, gate-receipts.py selftest | Wording and invalid `automated` kind | Aligned wording and selftest |

## Round 3 — 2 blockers, 1 major, 2 minors, 1 nit

| id | severity | where | finding | resolution |
|---|---|---|---|---|
| N-12 | blocker | §3.14.18/19 | Retirement clause landed in §3.14.18 instead of §3.14.19 | Moved to §3.14.19 end citing D306 and §3.15.30 |
| N-13 | blocker | D91, AC-448, §3.15.7 | "no URIs or titles" compound; missing exception-text AC | Split into three single-claim ACs |
| N-14 | major | AC-491 vs §3.15.15/D311 | Native texture handle omitted from AC | Split into three transport-mechanism ACs |
| N-15 | minor | AC-553..555 | PDF and CBZ page advance combined | Split by format |
| N-16 | minor | HANDOFF.md:7 | Stale statement and AC counts | Refreshed to final counts |
| N-17 | nit | §3.13.9 vs §3.15.18 | LRU wording drift | Aligned |
