# v1.4 Cold Spec Review Ledger (revision 37)

Contract: `spec/spec.md` revision 37, D1–D352, 924 ACs. Baseline pin: v1.3.0 commit `13d4d5b`, FROZEN revision 36, 698 ACs.

## Pass 1 — Cold review (DRAFT revision 37)

Verdict: BLOCKED. Findings:

| id | severity | summary | resolution |
|---|---|---|---|
| F-01 | blocker | Three-entry Tap paged prefetch cache conflicted with one-bitmap cap in §3.15.18/AC-509 and D262 | D340 scopes separate 3-entry cache, bounds it, supersedes one-bitmap clause of D262; §3.15.18, §3.17.4, AC-509 updated; AC-831–834 added |
| F-02 | blocker | §3.13.8/AC-215 always-scroll EPUB conflicted with Tap mode snap pages | D341 scopes continuous scroll to Scroll/Swipe, Tap snap pages, CFI both modes; §3.13.8, §3.17.2, AC-215 updated; AC-835–838 added |
| F-03 | blocker | Shared 48dp square dialog controls conflicted with full-width segmented bars | D342 scopes standalone icon buttons, defines 48dp 1px-bevel structured bars; §3.17.9/§3.17.11 corrected; AC-839–841 added |
| F-04 | blocker | Stale `Added folders` in §3.16.4/§3.16.6 and unreconciled D316 label clause | D343 scoped supersession of D316 label clause; §3.16.4/§3.16.6/§3.16.14/§3.17.12 updated to `Pinned folders` |
| F-05 | blocker | Missing `docs/V14-INTERFACES.md` and undefined v1.4 bridge schemas | D344 adds frozen `docs/V14-INTERFACES.md`; §5.1 mirrored; AC-801–803 rewritten; AC-842–857 added |
| F-06 | major | Duplicate Settings pinned-grants and pinned-folders lists | D345 defines one Pinned folders list from `pinned_folders`; `pinned_grants` internal only; §3.8.1, §3.16.14, AC-193/373/677 updated; AC-858–860 added |
| F-07 | major | Incomplete SAF root/child grant lifecycle and cascade | D346 defines `tree_grant` per kind, root unpin cascade, child/direct shortcut-only removal, revoked pruning, `GRANT_MISSING`; AC-861–868 added |
| F-08 | major | `pinned_folders` export representation unspecified | D347 omits `pinned_folders` entirely from `exportMetadata`; AC-798 rewritten; AC-869–872 added |
| F-09 | major | Contradiction between D120/D134 control forms and D332/D335 square controls | D348 scoped supersession of switch and Reading theme form clauses; cache-cap radios remain; §3.12.6, DC-17, AC-157 updated |
| F-10 | major | Missing single-claim ACs for §3.17 clauses | AC-756/835–896 cover global mode, retreat, lazy append, animation, cache retention, slide timing, exact tokens, sheet zoom, hidden-toolbar reset, ON/OFF, wrap, bar height, 3x type |
| F-11 | major | Missing coverage for schema, labels, privacy, HEIC/HEIF, maintenance | AC-897–922 cover schema, labels, About/Privacy/Diagnostics, HEIC/HEIF rendering, tests, flows, docs, ADR, spec verifiers |
| F-12 | major | Blanket no-file-management-actions wording conflicted with pin controls | §3.16.8, DC-23, AC-594 clarify metadata-only pin controls and enumerate banned mutations |
| F-13 | major | Vague or untestable new ACs | AC-707/724/736/756/785/789/798/817/822 rewritten as observable single claims |
| F-14 | major | 3x dynamic-type overflow coverage incomplete | AC-882–894 cover 3x type for toolbar, dialogs, Settings, pinned rows, actions, theme tiles, bar height |
| F-15 | minor | Over-broad or missing supersedes scoping | D350 scopes D160/D317/D262/D316 supersessions; §3.17.6/§3.17.19 updated |
| F-16 | minor | Stale or generic acceptance-flow reasons | All 924 entries mapped uniquely; changed/new/superseded reasons carry contract citations |
| F-17 | minor | Dark naming, contrast citation, stage drift | D351 normalizes Dark Platinum naming, records 4.70:1 on #121212 and 4.57:1 on #161514, corrects D339 stage to Stage 2 |
| F-18 | minor | Pruning-budget warnings without waiver | D349 records explicit revision 37 waiver; §3.17.18 and AC-923 added |

## Pass 2 — Verification/disposition loop

Verdict: READY TO FREEZE. All prior findings addressed. No new blockers or majors. Non-blocking minor residuals: clarify `pinnedFolders` filtering vs pruning in V14 doc, D342 lacks supersedes metadata annotation, three duplicate AC pairs, qualitative wording in AC-878/AC-817, historical D149 citation retained in append-only log. V14 wording and AC-131 naming were corrected before freeze; remaining minors are recorded and deferred.

## Closure

D352 records closure. Revision 37 is FROZEN with D1–D352, 0 OPEN, 924 ACs.
