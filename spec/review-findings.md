# Cold Spec Review — Findings and Dispositions (non-normative)

Reviewer: cold first pass (Stage 1, revision 1 → revision 2)
Input: `spec/spec.md` (DRAFT revision 1), `spec/decisions.md` (D1–D54), `spec/open-questions.md`

## Pass 1 findings and dispositions

| id | severity | where (section/line) | finding | why it matters | suggested resolution | disposition | amendment |
|---|---|---|---|---|---|---|---|
| B1 | blocker | §7 AC-2; §2.3; §3.5.1; §3.8 | AC-2 forbids all new files except `library.db`/`session.db`, but prefs, logs, and SQLite sidecars are created | Breaks AC-2 literally | Scope to book bytes; allow prefs/logs/sidecars | accepted | D55, AC-1, AC-3 |
| B2 | blocker | §8 PT-3; §3.3.1; §3.5.6 | Sequential 4 MB tail-missing buffer cannot render CBZ progressively or fit 500 MB under 256 MB cap | Breaks PT-3 and D12 claim | Require tail access or bound sequential ZIP to full-buffer cap | accepted | D56, §3.5.7, AC-17, PT-3 |
| B3 | blocker | §7 AC-12; §3.3.3; §3.4.1 | Hash backfill depends on streaming to EOF, but cache cap stops streaming | Breaks AC-12 above cap | Decouple hashing from retention | accepted | D57, §2.3, AC-7, AC-20 |
| B4 | blocker | §7 AC-20; §2.5; D51 | Android intent filters are static; Settings cannot edit Sharesheet claims | Breaks AC-20 | In-app gating with static safe-P0 claims | accepted | D58, §2.5, AC-40 |
| B5 | blocker | §7 AC-29; §3.10.1; §5.3–5.4 | Root prose docs have no `lib/` counterpart | Breaks AC-29 | Scope 1:1 to feature directories; exempt root prose | accepted | D59, §3.10.1, AC-54, AC-55 |
| B6 | blocker | §7 AC-15; §4 | Buffered pages exist only in Tier 3 | Breaks AC-15 for Tier 1/2 | Qualify to Tier 3; define Tier 1/2 behavior | accepted | D60, AC-29, AC-30 |
| M1 | major | §2.1; §3.2.3; §3.5.5; §5 | Tier 2 conflates single-document source with folder enumeration; precedence undefined | Incoherent 3-tier architecture | Split tree-grant service; seekability first | accepted | D61, §2.1, §3.2.3 |
| M2 | major | D47, D53; §3.6.4; DC-11/12 | UnRAR license is non-OSI; Apache-2.0 applies to app code only; notices not embedded in APK | Distribution compliance misrepresented | State exception, pin Pdfium, embed notices | accepted | D62, §3.6.4, AC-36, DC-11/12 |
| M3 | major | §3.5.3 | zip4j `ZipFile` needs `File`; `ZipInputStream` is sequential | Random page access impossible | Commons Compress `ZipFile` over `SeekableByteChannel` | accepted | D63, §3.5.3, AC-11 |
| M4 | major | §3.1; D38, D45 | No entry flow obtains `ACTION_OPEN_DOCUMENT_TREE` | AC-8 preconditions unreachable | Add tree-grant Settings flow | accepted | D64, §3.1.4, AC-41 |
| M5 | major | §3.4.1; §3.6.1; AC-16 | Hash/upsert unordered relative to validation | Rejected archive may write a row | Validate before any DB write | accepted | D65, §3.4.1, AC-31 |
| M6 | major | §3.3.4; §4 | `onTrimMemory` unconditionally deletes active `session.db` | Contradicts readable-page guarantees | Restrict trim to closed/stale sessions | accepted | D66, §3.3.4, AC-6 |
| M7 | major | §2.4; §2.2; D13, D21 | Tier 3 UUID stored in SHA-256 `books.id` | Orphaned metadata on incomplete streams | Add `session_uuid` PK with nullable `id`; merge on backfill | accepted | D67, §2.2, AC-21, AC-22 |
| M8 | major | §3.10.2 | Several §3 rules had no AC | Self-contradictory coverage rule | Add ACs for all testable rules | accepted | §7 expanded to AC-1..AC-60 |
| M9 | major | §7 | Multiple ACs bundled independent claims | Ambiguous pass/fail in ac-runner | Split into single-claim ACs | accepted | §7 AC-1..AC-60 |
| M10 | major | §3.4.4; §4; AC-14 | No cadence or Tier 3 path for external edits | AC-14 untestable | Limit to seekable open/page-turn checkpoints | accepted | D68, §3.4.4, AC-28 |
| M11 | major | D49; §3.11.2; §5.5 | CI on every push conflicts with no-push gate | CI gate unexercisable | Distinguish local sweep from Stage 9 remote push | accepted | D69, §3.11.2, AC-59 |
| M12 | major | §3.8.1–3.8.2; D9 | "Exactly six areas" contradicted by "additionally provides" | Ambiguous enumeration | Place export and log viewer inside existing areas | accepted | D70, §3.8.1, AC-37, AC-38 |
| m1 | minor | decisions.md header; D19 | Header still said "InPlace Reader"; D19 not annotated in log | Stale naming | Update header; keep entries append-only (D53 supersedes D19) | accepted | Header updated to Locus Reader; entries immutable |
| m2 | minor | §2.4; D7, D20 | Per-format locators lacked a cited decision | Untraceable normative statement | Add D71 | accepted | D71, §2.4 |
| m3 | minor | §4; AC-16; §3.5.6 | Rejection scope mismatch; no cap-failure row | Inconsistent failure behavior | Whole-archive rejection + cap row | accepted | §4, AC-17, AC-31 |

## Pass 2 findings and dispositions (revision 2 → revision 3)

| id | severity | where (section/line) | finding | why it matters | suggested resolution | disposition | amendment |
|---|---|---|---|---|---|---|---|
| DISP-B1..B6 | addressed | D55–D60 | All six pass-1 blockers resolved | — | — | accepted | D55–D60 |
| DISP-M1 | partially | §3.2.3 vs §2.1 | Tier 2 unreachable | N1 | Rewrite Tier selection | accepted | D73 |
| DISP-M2 | addressed | D62 | Licensing clarified | — | — | accepted | D62 |
| DISP-M3 | addressed | D63 | Commons Compress selected | — | — | accepted | D63 |
| DISP-M4 | addressed | D64 | Tree-grant flow added; Picker control lacked AC | N4 | Add AC-60 | accepted | D64, D76 |
| DISP-M5 | addressed | D65 | Validation ordered before DB writes | — | — | accepted | D65 |
| DISP-M6 | addressed | D66 | Trim guard added | — | — | accepted | D66 |
| DISP-M7 | partially | D67 | Merge/annotation re-key underspecified | N2, N3 | Matching key + atomic re-key | accepted | D74, D75 |
| DISP-M8 | partially | §3.10.2 | Five §3 rules lacked ACs | N4 | Add ACs | accepted | D76, AC-60..86 |
| DISP-M9 | partially | §7 | Six ACs remained multi-claim | — | Split all ACs | accepted | §7 AC-1..AC-86 |
| DISP-M10..M12, m1..m3 | addressed | D68–D71 | All remaining resolved | — | — | accepted | D68–D71 |
| N1 | blocker | §3.2.3 vs §2.1 | Tier 2 unreachable | Three-tier pipeline collapses | Explicit tree-grant branch | accepted | D73, §3.2.3, AC-12, AC-69 |
| N2 | blocker | AC-21; §3.4.3 | Incomplete row has no hash to match | Re-link unfalsifiable | Match by `last_uri + size + mtime`, then backfill | accepted | D74, §2.4, AC-28, AC-29 |
| N3 | major | §2.2; AC-22, AC-27 | Merge re-key rule missing | Annotations orphaned | Atomic re-key + union merge | accepted | D75, §3.4.1, AC-30..32 |
| N4 | major | §3.10.2 | Five §3 rules lacked ACs | Coverage false | Add five ACs | accepted | D76, AC-60, AC-61, AC-69, AC-73, AC-10 |
| N5 | major | §3.3.2; §4; AC-19 | Post-cap `ChunkResolver` deadlock | Unbounded hang | 5 s bounded wait with notice | accepted | D77, §4, AC-24, AC-25 |
| N6 | major | §3.5.7; D56 | Ranged providers imply infeasible fourth tier | HTTP range conflicts with D27 | Sequential-only Tier 3 | accepted | D78, §3.5.7, NG-8, PT-3 |
| N7 | major | §3.4.4; AC-28 | Full hash per page turn unthrottled; reload identity undefined | Heavy I/O and orphaned metadata | Async 5 s throttle + D75 re-key | accepted | D79, §3.4.4, AC-41, AC-42 |
| N8 | minor | §5 diagram | Folder enumeration drawn under `SeekableSource` | Misleads implementers | Separate path in diagram | accepted | §5 diagram |
| N9 | minor | D62; §3.6.4; AC-36 | Pdfium artifact unpinned | License verification impossible | Pin `io.github.oothp:pdfium-android:1.9.5-beta01` | accepted | D80, §3.5.2, §5.7, AC-18, AC-53 |
| N10 | nit | §8 PT-2, PT-3, PT-5 | Budgets lacked decision citations | Untraceable targets | Add D80 covering budgets | accepted | D80 |

## Pass 3 findings and dispositions (revision 3 → revision 4)

| id | severity | where (section/line) | finding | why it matters | suggested resolution | disposition | amendment |
|---|---|---|---|---|---|---|---|
| DISP-N1..N10 | addressed | D73–D80 | All ten pass-2 findings resolved | — | — | accepted | D73–D80 |
| N1 | blocker | AC-23; §3.3.2; §4 | Unconditional blocking vs beyond-cap 5 s abort; in-cap stall unbounded | AC-23 breaks; infinite hang possible | Scope blocking to in-cap; 10 s in-cap failure | accepted | D82, §3.3.2, AC-23, AC-87 |
| N2 | blocker | AC-29; §2.4; §3.4.3 | `last_uri + size + mtime` unusable on stale URI and unknown EOF size | Re-pick cannot match stale-URI rows | Match by provider root + display name with confirmation; fresh-row fallback | accepted | D83, §2.2, §3.4.3, AC-29, AC-91 |
| N3 | major | AC-25; §4; AC-22 | "Current page readable" conflicts with no-page cap error | Unfalsifiable precondition | Qualify with "if a page is displayed" | accepted | D84, §3.3.3, §4, AC-25 |
| N4 | major | §3.4.4; AC-42 | Reload migration for different hash undefined; validation order unclear | Orphaned annotations / stale CFIs | Distinct atomic re-key/migrate transaction with validation and locator clamp | accepted | D85, §3.4.4, AC-42, AC-90 |
| N5 | major | §3.2.3; §3.10.2 | No AC for Tier 2 selection or read-only Tier 2/3 | Coverage false | Add two ACs | accepted | D86, AC-88, AC-89 |
| N6 | major | §3.5.2; AC-18 | Pdfium AAR `PdfiumCore` is `pread`-bound | Contract understates JNI work | State app-owned shim against pinned `libpdfium.so` | accepted | D87, §3.5.2, §5.7, AC-18 |

## Pass 4 findings and dispositions (revision 4 → revision 5)

| id | severity | where (section/line) | finding | why it matters | suggested resolution | disposition | amendment |
|---|---|---|---|---|---|---|---|
| DISP-N1..N6 | addressed | D81–D87 | All six pass-3 findings resolved | — | — | accepted | D81–D87 |
| N1 | blocker | §3.4.3; §4; AC-28, AC-29 | NULL-`id` rows stranded when `last_uri` still grantable; D75 merge cannot absorb them | Orphaned progress/annotations | Offer resume regardless of grantability; attach `session_uuid`; absorb on backfill | accepted | D88, §3.4.1, §3.4.3, §4, AC-116..118 |
| N2 | major | §3.3.2; AC-23, AC-87 | AC-23 unconditional blocking contradicts 10 s stall abort | Literally false on stalled writer | Qualify AC-23 | accepted | D89, AC-23 |
| N3 | major | §2.2; §3.4.3; AC-29 | `provider_root` unpopulatable for arbitrary SAF providers | Infeasible match key | Populate `authority`, `display_name`, nullable `provider_root`; confirm match | accepted | D90, §2.2, §2.4, §3.4.1, AC-119 |
| N4 | major | §7 | Six ACs remained compound | Partial pass/fail ambiguity | Split all ACs into single claims | accepted | D91, AC-1..AC-122 |
| N5 | major | §3.4.2; §4; §3.10.2 | No AC for atomic progress transaction or rollback | Coverage false | Add two ACs | accepted | D92, AC-120, AC-121 |

## Verdict

Pass 1: NOT FROZEN — 6 blockers, 12 majors, 3 minors. All accepted; revision 2 (D55–D72, AC-1..AC-60) handed back to the same reviewer.
Pass 2: NOT READY — 2 blockers, 5 majors, 3 minor/nit. All accepted; revision 3 (D73–D80, AC-1..AC-86) handed back to the same reviewer.
Pass 3: NOT READY — 2 blockers, 4 majors. Oracle extended the review loop (D81); all accepted; revision 4 (D81–D87, AC-1..AC-91) handed back to the same reviewer.
Pass 4: NOT READY — 1 blocker, 4 majors. Oracle extended the loop; all accepted; revision 5 (D88–D92, AC-1..AC-122) handed back to the same reviewer.
Pass 5: 1 major (AC-29, AC-48 compound). Accepted; revision 6 (D93, AC-1..AC-124) handed back to the same reviewer for final disposition.
