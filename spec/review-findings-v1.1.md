# Cold Spec and Security Review: v1.1 Extension (D171-D213)

Reviewers: cold spec reviewer `ses_d4ea922e2ffezqEjJ9IH1uDupA` and fresh security/corpus reviewer `ses_d4ea922ddffeyTpB7926qJ7n69`. Non-normative record.

## Pass 1 cold spec findings and dispositions (D212)

| id | severity | where | finding | disposition |
|---|---|---|---|---|
| B-1 | BLOCKER | §3.13.3, AC-182 vs AC-61/62/112, §3.1.3, §4 | incomplete supersession of system picker and empty-state rules | ACCEPTED: §3.1.2/3/4, §4, AC-60/61/62/112 amended with (D175) |
| B-2 | BLOCKER | §3.13.6, AC-191 vs AC-150, DC-2 | metadata-only AC-150 still active and mis-cited | ACCEPTED: AC-150 and DC-2 amended with (D180) (D201), §3.13.6 note corrected |
| B-3 | BLOCKER | §3.13.15, AC-208 vs §3.4.2, AC-120 | deferred Tier 3 write contradicts atomic every-turn write | ACCEPTED: §3.4.2 and AC-120 qualified with (D190) |
| B-4 | BLOCKER | §3.13.13, AC-204 vs AC-68, §3.7.1 | pan-when-zoomed contradicts unqualified page turn | ACCEPTED: §3.7.1 and AC-68 qualified to "at 1x zoom" (D187) |
| B-5 | BLOCKER | AC-183, AC-193, AC-205, AC-216, AC-220 | compound ACs break D91 | ACCEPTED: all compound ACs split; §7 now AC-182..AC-238 single-claim |
| B-6 | BLOCKER | §3.13.3/4 vs §3.1.4, AC-60, AC-59 | competing grant stores and missing migration | ACCEPTED: AC-60 retired, §3.1.4 defines migration from `folder_grant` to pinned table (D175) (D178) |
| M-1 | MAJOR | §3.13.17 | cites nonexistent blanket DTD rule in §3.6.1 and undefined SEC-07 | ACCEPTED: cites `EpubRenderer.parseXml` (SEC-07, D99) baseline |
| M-2 | MAJOR | §3.13.8/16/18/19 | four mis-targeted supersession notes | ACCEPTED: citations corrected to actual baseline sections |
| M-3 | MAJOR | §3.13.6/12/18, AC-193/206/215 | unbounded "bounded in memory" claims | ACCEPTED: 2048 px longest-side, 250 ms timeout, 4096 px, 16 MP ceilings pinned |
| M-4 | MAJOR | §3.13.2, AC-221 | absolute personal corpus path and undefined pass criteria | ACCEPTED: `LOCUS_CORPUS_ROOT` parameter, local hash manifest, explicit per-file PASS conditions |
| M-5 | MAJOR | §3.13.3, AC-182/183 | browser root and permission bootstrap unspecified | ACCEPTED: §3.13.3 and AC-195/196 define `ACTION_OPEN_DOCUMENT_TREE` or pinned root with SAF-only enumeration |
| M-6 | MAJOR | §4, §3.13.16 | §4 error matrix not amended | ACCEPTED: GRANT_MISSING and Tier 3 deferred-write rows added; §4 named in §3.13.15/16 |
| N-1 | MINOR | §3.13.23, AC-223, §5.6 | process assertion and missing v1.1 signing inheritance | ACCEPTED: reframed as pre-release eligibility gate; §5.6 cites (D177) and D46/D69 override is v1.0.1-only |
| N-2 | MINOR | §3.13.24 | meta claims in normative §3 | ACCEPTED: removed from §3; (D209) (D210) cited in §3.13.1 baseline |
| N-3 | MINOR | DC-21, AC-184 | missing (D198) and 1px bevels | ACCEPTED: DC-21 cites (D198), AC-185 names 1px bevels |
| N-4 | MINOR | §3.13.3, AC-186/187 | weak disabled-format copy and styling | ACCEPTED: reason names Settings format-handler toggle, 1px bevels specified |

## Pass 1 security and corpus findings and dispositions (D213)

| id | severity | where | finding | disposition |
|---|---|---|---|---|
| D192-1 | BLOCKER | §3.13.17, AC-213/214 | "benign internal DTD" undefined and contradicted corpus (0 internal subsets, 292 bare DOCTYPE, 322 PUBLIC DTDs) | ACCEPTED: D211 replaces algorithm with reject `<!ENTITY` and internal subsets, strip standalone DOCTYPE prolog in one linear-time size-bounded pass, re-scan and fail closed, keep parser hardening |
| D180-1 | MAJOR | AC-192 | missing `session.db` exception | ACCEPTED: AC-198 says "outside session.db or any library.db column"; AC-199 adds `"r"`-only PFD and no image cache |
| D179-1 | MAJOR | §3.13.5, AC-189/190 | incoming directory VIEW URI grant guard missing | ACCEPTED: AC-192/193/194 require content:// read-permission check, read-only flag persistence on success, and revoked pin pruning |
| D183-1 | MINOR | §3.13.9, AC-196/197 | unbounded spine LRU and WebView hardening unpinned | ACCEPTED: AC-205 LRU window, AC-206 freezes LOAD_NO_CACHE, allowFileAccess=false, allowContentAccess=false, blockNetworkLoads=true |
| D193-1 | MINOR | §3.13.18, AC-215 | mis-cited §3.5.3 and inconsistent decode ceilings | ACCEPTED: §3.13.18 cites `ArchiveRenderer` image handling via §3.5.3 (D63), unified 2048 px ceiling across CBZ, folders, and covers in AC-200/227/228 |
| COHERENCE-1 | MINOR | decisions.md header, AC-61/150, DC-2 | stale count and unretired rules | ACCEPTED: count 213, explicit retirements in §3.1/§3.12/§7/§9 |

## Pass 2 dispositions (D214)

Prior B-1, B-2, B-3, B-4, M-2, M-4, M-5, M-6, N-1, N-2, N-3, N-4, D180-1, D179-1, D193-1 ADDRESSED. B-5, B-6, M-1, M-3, D192-1, D183-1, COHERENCE-1 PARTIAL, generating NEW-B1..NEW-B3, NEW-M1..NEW-M4, NEW-N1..NEW-N3. All were adjudicated in D214: 91 single-claim ACs AC-182..AC-272 (272 total), §3.4.5 amended, AC-59 retired, undefined SEC-07/D99 citation removed, standalone DOCTYPE prolog defined including PUBLIC/SYSTEM identifiers, numeric caps pinned (4 spine documents or 4 MB LRU, 64 KiB prolog scan, 8 MB XML decode), D172 supersession list corrected, §5.1 diagram refreshed.

## Pass 3 dispositions (D215)

Prior NEW-B1..NEW-B3, NEW-M1..NEW-M4, NEW-N1..NEW-N3 ADDRESSED. New NEW3-B1 (AC-260 compound), NEW3-M1 (dropped content:// scheme AC), NEW3-M2 (AC-150 compound), NEW3-N1..NEW3-N4 adjudicated in D215: AC-260 and AC-271 split, AC-150 retired as redundant, standalone content:// AC restored, §3.13.18 narrowed to WebP, D214 count corrected, cosmetic drift fixed. §7 now AC-182..AC-275 (275 total).

## Pass 4 dispositions (D216)

Prior NEW3-B1, NEW3-M1, NEW3-M2, NEW3-N2..NEW3-N4 ADDRESSED. NEW3-N1 and NEW4-N1/N2 minor housekeeping fixed in D216. VERDICT: READY TO FREEZE, FROZEN revision 25, D1–D216, 275 ACs, 0 OPEN.
