# v1.3 Spec Review Findings and Dispositions

Contract: `spec/spec.md` revision 35 draft (v1.3 amendment, D316-D320)
Baseline: FROZEN revision 34 at commit `b3d09e1`, 576 ACs
Reviewer: fresh read-only subagent session (cold pass + verification pass)

## Cold pass findings

| id | severity | where | finding | resolution |
|---|---|---|---|---|
| F-01 | blocker | AC-62 vs §3.1.3/§3.16.1/AC-579 | AC-62 required two browse buttons contradicting single-entry rule | AC-62 rewritten, AC-112 retired, flows aligned |
| F-02 | blocker | §3.13.3 | Old SAF-only sole-entry wording and label conflicted with §3.16 | §3.13.3 rewritten as explicit supersession |
| F-03 | blocker | §4 matrix | Launcher row still prescribed Browse files and Browse folders | Row now single Browse files action |
| F-04 | blocker | DC-21 | Compact pinned-folder row still required | Marked superseded by §3.16.1/D317 |
| F-05 | blocker | V11/V13/spec | No-file:// invariant conflicted with internal file: handles | Explicit internal read-only exception in §3.14.4, §3.16.12, §5.1, V11/V13 |
| F-06 | blocker | §3.16.23/AC-631/634/gates | Baseline gates and tests failed on required v1.3 changes | D320 authorizes predicate and UI test updates |
| F-07 | major | §2.5 | Image folders still tree-URI only | Direct-storage image folders added |
| F-08 | major | V11 vs §3.16.22 | browserChildren result envelope conflict | Frozen {children} envelope and supersession stated |
| F-09 | major | V11 vs V13 | epubEvent enum conflict | One six-event set frozen across docs/spec |
| F-10 | major | D318/V13/§3.16.19/AC-619 | Event set disagreed and asset dispatch tests missing | D318 corrected, exact set frozen, AC-680..683 added |
| F-11 | major | AC-291/339..343/§3.14.15 | SAF DocumentsContract rules applied to direct listings | Scoped to SAF added folders; direct metadata rule added |
| F-12 | major | §3.15.23/AC-533 | OpenableColumns rule applied to direct folders | Scoped to SAF; File.name defined for direct |
| F-13 | major | data model/§3.4/AC-119/293 | Direct rows had no metadata mapping; export could leak paths | §3.16.24 fields, export redaction, AC-293 scoped, §4 row |
| F-14 | major | §3.16.1/AC-62/112/flows | Empty-state copy untraced by active AC | AC-635..637 added, AC-112 retired, flow remapped |
| F-15 | major | §3.16.6/7 | Locations/breadcrumb navigation lacked ACs | AC-638..643 added |
| F-16 | major | §3.16.4/9/11 | Folder meta/semantics/fallback ACs missing | AC-644..651 added, meta defined |
| F-17 | major | §3.16.12/3/13 | Direct read-only/no-handoff/error path ACs missing | AC-652..655 added |
| F-18 | major | §3.16.17/§4 | Direct Recents lifecycle and revoked AFA matrix row missing | AC-659..661 and §4 row added |
| F-19 | major | V13 vs §3.16.22/§5.1 | Bridge payload obligations not mirrored or tested | Mirrored in §3.16.22/§5.1; AC-662..676 added |
| F-20 | minor | §3.16.4 | Direct roots not qualified by All Files Access | Statement qualified |
| F-21 | minor | V13 | Dotfile omission scoped to direct only | Applies to all listings |
| F-22 | minor | AC-191/598 | Exact arrow copy not asserted | Both assert `Settings → Format handlers` |
| F-23 | minor | AC-577..634 | Traceability and compound AC gaps | AC-611/678/679/677/685 split/added; Tearmoon and baseline statements added |
| F-24 | minor | acceptance-flows | Decision reasons drifted | AC-632 D316, AC-631/634 D320 |
| F-25 | minor | AC-600 | Direct image-folder order/no-copy not asserted | AC-657/658 added |
| F-26 | minor | AC-192/370 | Wrong superseding section cited | Now cite §3.16.1 |
| F-27 | nit | D316/V13 | Typo and citation format | Corrected |
| F-28 | nit | decisions header | Completeness history missing v1.3 | Appended |

## Verification pass 1

F-01 through F-28 addressed except F-16 and F-19 partial, with new majors R-01 (browserLocations removable optionality drift) and R-02 (missing single-claim ACs for several new clauses). Fixes applied: V13 and §3.16.22 make all four browserLocations keys required with folder roots removable=false; AC-686..AC-696 added for folder-row name, direct cover image-folder handles, direct title/size/mtime, direct mtime/MIME, direct image-folder File.name, and baseline revision/AC count/APK SHA-256.

## Verification pass 2

F-16, F-19, R-01, and R-02 addressed. Reviewer returned NO BLOCKERS OR MAJORS. Spec revision 35 FROZEN with D1-D321, 0 OPEN, 696 ACs (D321).
