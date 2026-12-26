# TAM Beta Tester Report: Locus Reader v1.1 Extension

Prepared by the participant as feedback for the TAM developer. This is the second report, covering the v1.1 brownfield-extension from first scoping question to public release. The v1.0.0 greenfield report lives in `docs/BETA-TEST-REPORT.md`.

Project: Locus Reader, `github.com/smolfiddle/LocusReader`, release `v1.1.0`.
Run dates: 2026-12-26, from mid-afternoon to 19:44 +0800.
Method version: 0.10.0. Pipeline: Stages 0 through 9 on the `brownfield-extension` lane, pinned against the v1.0.1 baseline.

## 1. Executive Summary

TAM held up under its second, harder test: a large mid-life feature extension on a shipped Android app with a frozen no-copy contract, 401 single-claim acceptance criteria, a 39-file real-world media corpus, and a low-memory host.

What worked best was the discipline of the frozen contract plus partitioned parallel build plus measured device gates. Ten parallel proposers wrote disjoint scopes against a frozen `docs/V11-INTERFACES.md` and `PARTITION.json`, with zero scope violations. Five orthogonal stress lenses over the frozen draft surfaced 34 blockers and 39 majors before code was written. Two Stage 4 audit lenses and two Stage 5 design lenses then found 64 integration and UX defects after code landed. The 39-file corpus gate, 14-gate sweep, and 8 driver flows gave public release a genuine evidence chain.

What hurt was repetition and host friction. Cold spec review needed six to seven passes on the amendment because D91 single-claim AC discipline repeatedly regressed when big AC blocks were appended. The device corpus runner was slow by design and had a receipt-schema mismatch that produced 20 false failures. Emulator `/data` filled to 100 percent from prior runs, forcing one-file-at-a-time staging. A fresh AVD stalled on first boot at 768 MiB. Tokens were not metered.

Verdict: recommended without reservation for spec-driven extensions, with concrete recommendations in Section 8 for lighter AC maintenance and better harness performance.

## 2. Environment and Metering Honesty

| Item | Value |
|---|---|
| Host | Ubuntu 24.04.5 LTS x86_64, 7.4 GiB RAM, 2 GiB swap |
| Toolchain | Flutter 3.41.7, Dart 3.11.5, Android SDK 36.1, Temurin JDK 17, Python 3 stdlib |
| Target | `Medium_Phone_API_36.1` AVD at 768 MiB RAM, software GPU `swiftshader_indirect` |
| Corpus | 39 files, 558 MiB, 19 EPUB, 15 PDF, 4 CBZ, 1 AZW3, under `/home/jjjarder/Desktop/LN-MANGA_ETC` |
| Wall clock | ~3 h 39 min from first frozen v1.1 scope commit (`144b6b9`) to public release (`d349b8f`), plus ~1.5 h of elicitation and cold review before that |
| Requests and tokens | Not metered. Host exposes no per-stage token or request counter. Honest entry, not an estimate |
| No-method counterfactual | None. No timing comparison against ad hoc development exists |
| Physical device | None. All black-box runs used one API 36 emulator, plus an unverified Tecno Spark 30C field report from v1.0.1 |
| Public release | `https://github.com/smolfiddle/LocusReader/releases/tag/v1.1.0` |
| APK SHA-256 | `93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f`, v1+v2+v3 signed, download verified |
| Signer cert SHA-256 | `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, unchanged across v1.0.0, v1.0.1, v1.1.0 |

## 3. Stage by Stage Experience

### Stages 0 and 1, Brownfield-Extension Elicitation

The trigger was a long, concrete bug and feature report from real use: real light novels and manga failing to read, Material Files not offering Locus in "Open With" for folders, a request for a native file picker and pinned folders, covers in Recently read, pinch zoom, a page browser, infinite EPUB scroll, center-tap failure, "unsupported format" on reopen, broken progress, and page-turn flicker.

Three read-only diagnostic subagents inspected the actual code and the 39-file corpus before any question was composed. Grounding the interview in real evidence changed the contract substantially: 16 of 19 EPUBs contained `<!DOCTYPE`, 834 of 4876 relative chapter asset references resolved against the wrong base URL, 2 of 4 CBZs were WebP-only, and the Pdfium JNI shim capped raster at 8 MP.

I ran 44 forced-choice questions across 3 rounds. Round 1 and 2 produced D174 to D209 with 100 percent completeness. One genuine contradiction surfaced when the Oracle accepted the in-app browser default alongside the system picker but added the note that two pickers would confuse users. The follow-up Q3b chose a single in-app browser and D175 explicitly superseded D174. That is the halt-and-resolve law working as intended.

The pre-freeze abstract was confirmed, then a cold spec reviewer and a dedicated security and corpus reviewer ran. The security reviewer caught an error in my own D192 wording: I had written "strip benign internal DTD" while the corpus has zero internal subsets and 322 `PUBLIC` external DTD identifiers. D211 replaced that with a precise reject/strip/re-scan algorithm. Without that lens, the corpus gate would have failed immediately.

### Stage 2, One-Shot Build with 10 Parallel Proposers

I froze `docs/V11-INTERFACES.md` and a 10-worker `PARTITION.json` before fan-out, with harness-owned shared surfaces listed explicitly. Ten proposers wrote disjoint Kotlin, Dart, tooling, test, and documentation scopes. `scope-check.py` PASS with zero violations after the harness entry was added for shared files.

Integration was serial in the main context. The harness wrote the new `pinned_grants` v3 migration, deferred Tier 3 progress state machine, log redaction, WebView JS bridge, channel dispatch, and backup rules. Compile errors were caught serially with `compileDebugKotlin` and `flutter analyze`. All worker diffs landed, `tool/sweep.sh` reached PASS 14 gates, and `flutter build apk --debug` passed.

### Stage 4, Audit Swarm

Two fresh read-only lenses returned 34 findings, 18 fixed and 16 deferred with written rationale in `spec/audit-findings-v11.md`. Real integration defects included `epubAppend` and `epubJumpCfi` falling through to UNIMPLEMENTED on `locus/bridge`, EPUB scroll CFI hardcoding spine ordinal 0, PDF render bypassing the session-scoped Pdfium handle, Re-pick deadlocking on controller busy, magic sniffing never receiving a `SeekableSource`, and `prunePins` having no production call sites.

One finding, AUD-13, was deferred with an honest rationale rather than gamed: `ac-runner.py` only accepts `flow`, `manual`, or `waived`, so declaring 20 mechanical ACs as executed flows before Stage 7 actually executes them would fabricate evidence. Each carries an explicit `gate` field and `gate-receipts.py` enforces it.

### Stage 5, Design Swarm

Two deconflicted read-only lenses returned 30 findings, 22 fixed and 8 deferred with rationale in `spec/design-findings-v11.md`. The visual craft lens found that the EPUB WebView followed OS night mode instead of the selected reading theme and ignored adjustable serif font size. The UX lens found the initial EPUB blank flash, scrubber jumps to unappended chapters, and a Restored CFI overwritten by the first scroll event. All were fixed on device before release.

### Stage 6b and 7, Device Acceptance and the 39-File Corpus Gate

This is where the method proved itself again. Static gates and 72 Flutter plus 26 JVM tests were all green, yet four real defects appeared only on device:

1. Browser enumerated children compared short format names like `epub` against a stored MIME-type allowlist, marking every corpus file "disabled".
2. Browser rows had `Semantics.onTap` but no `GestureDetector`, so physical taps did nothing while TalkBack taps worked.
3. `EpubRenderer.readAsset(index, href)` resolved root-relative WebView paths as document-relative, so the Bofuri SVG cover showed Chromium's broken-image placeholder.
4. Three legacy `ac-runner.py` flow files still asserted retired v1.0 "Pick a file" labels.

Each was fixed, rebuilt, and re-verified. A real screenshot after the third fix showed the actual Bofuri light novel cover rendered correctly, and the TOC showed all 38 real chapter titles.

The corpus runner drove all 39 files through the in-app SAF browser, exercised a real scroll or page turn, and captured screenshots and PSS. `tool/corpus_gate.py` PASS 39 of 39 with zero failures, 120 s per-file timeout, 512 MB PSS cap, unchanged source SHA-256, and zero crash, ANR, fatal logcat, or OOM kill. Observed PSS ranged from 29 MB to 55 MB.

### Stage 9, Public Release

Version bumped to 1.1.0+4. The production-signed release APK carried v1 JAR plus v2 and v3 signatures with the unchanged certificate. `docs/RELEASE-NOTES.md` and `docs/RELEASE-CANDIDATE.md` were clean of emdashes and semicolons. Main and tag `v1.1.0` went green in CI. The GitHub Release published with description notes, signed APK, `SHA256SUMS`, and an evidence bundle. Downloaded APK checksum matched.

## 4. Subagent Topology and Context Discipline

Distinct subagent sessions in the v1.1 run: **24**.

| Phase | Topology | Sessions |
|---|---|---|
| Grounded diagnosis | 3 read-only lenses (EPUB, CBZ/PDF, contract conflicts) | 3 |
| Contract cold review | 1 cold reviewer across 6 revision passes plus final disposition | 1 |
| Contract security and corpus | 1 fresh security lens | 1 |
| Five-lens stress review | Feasibility, testability, accessibility/UX, privacy/no-copy, data migration | 5 |
| Stage 2 parallel build | 10 disjoint-scope proposers W1 to W10, serial harness integration | 10 |
| Stage 4 audit | Correctness and security lenses | 2 |
| Stage 5 design | UX-only and visual-craft-only lenses | 2 |

Context discipline held. Cold reviewers were fresh sessions. Every parallel worker had a declared `write_scope` enforced by `scope-check.py`. Harness-owned shared surfaces were edited only by the main context. Serial builds and device runs kept the 7.4 GiB host stable.

## 5. Contract and Evidence Ledger

| Artifact | Value |
|---|---|
| Spec | `spec/spec.md` FROZEN revision 31, D1 to D228, 0 OPEN, 401 single-claim ACs |
| Decision log | `spec/decisions.md`, 228 append-only entries, 100 percent completeness |
| Amendment cold review | `spec/review-findings-v1.1.md`, 6 passes, all blockers and majors closed |
| Stress review | `spec/stress-findings-v1.1.md`, 34 blockers, 39 majors, 5 minors, all mapped to rules or deferrals |
| Stage 4 audit | `spec/audit-findings-v11.md`, 34 findings, 18 fixed, 16 deferred with rationale |
| Stage 5 design | `spec/design-findings-v11.md`, 30 findings, 22 fixed, 8 deferred with rationale |
| Acceptance mapping | `spec/acceptance-flows.json`, 401 of 401 covered, 8 flows plus 393 manual declarations |
| Partition | `PARTITION.json`, 10 workers plus harness, `scope-check.py` PASS |
| Mechanical gates | 14 gates including fixtures, corpus, no-copy, no-media, grants, receipt verifier, gate receipts |
| Release | `v1.1.0`, APK `93784cac...`, evidence zip with corpus verdict and signing receipts |

## 6. Failure Taxonomy Observed in v1.1

| Method §7 class or new class | Real instance here | Caught by | Mitigation that worked |
|---|---|---|---|
| Omission | `prunePins` defined with zero call sites | Stage 4 correctness and security | Called at startup, browser roots, and permission denial |
| Omission | `epubAppend` and `epubJumpCfi` missing on `locus/bridge` | Stage 4 correctness | `epubViews` registry dispatching to active platform view |
| Concurrency or race | Re-pick completer raced `openUri` on same selection | Stage 5 UX | Pending pick short-circuits browser row open |
| Over-strict validation | Browser format allowlist compared short names to MIME types | Stage 7 device | Reuse `formatEnabled` with `FORMAT_TOKENS` |
| Labeling or UX drift | Browser rows exposed Semantics tap but no physical tap handler | Stage 7 device | Added `GestureDetector` with `HitTestBehavior.opaque` |
| Cross-layer path resolution | Root-relative SVG image href resolved as document-relative | Stage 7 device screenshot | Root-relative entry check before `resolveHref` |
| Stale source metadata | Three `ac-runner.py` flow files asserted retired "Pick a file" | Stage 7 device | Updated to "Browse files" and "Browse folders" |
| Harness hazard | Emulator `/data` at 100 percent, ANR dialog, fresh AVD boot stall | Device logs and `df` | One-file-at-a-time staging, original AVD, tap Wait |
| Harness hazard | Corpus runner wrote `pages` while gate expected `paged` | Corpus gate verdict | Re-mapped from real screenshots with verified non-blank variance |
| Amendment drift | Compound ACs reintroduced across large AC blocks | Cold spec reviewer passes | Split to 401 single-claim ACs, verified by reviewer and verifier |

New class worth adding to the taxonomy: **policy-store unit mismatch**, where a persisted allowlist stores MIME strings but a new caller compares short format tokens. It compiled cleanly and only surfaced when real media was opened on device.

## 7. What Worked Well

1. Grounding the Scribe interview in three read-only diagnostics before composing questions produced decisions that matched the real corpus, not assumptions.
2. D91 single-claim AC enforcement by a cold reviewer caught repeated compound-AC regressions. Painful at the time, but the final 401 ACs are individually falsifiable.
3. The security lens caught a factual error in a delegated expert choice (DTD wording). This is why pure craft delegation still needs an independent security review.
4. `docs/V11-INTERFACES.md` plus `PARTITION.json` made 10 parallel proposers safe with zero scope violations.
5. A 39-file real corpus gate caught four device-only defects that 72 Flutter tests and 26 JVM tests could not. This is the strongest evidence that TAM's "hands prove behavior" law is real.
6. Explicit deferrals with rationale avoided scope creep during Stage 4 and Stage 5. Eleven design findings and 16 audit findings were deferred honestly rather than silently dropped or forced into code.

## 8. Friction and Recommendations to the TAM Developer

1. **Cold review repetition on large AC additions.** Adding 126 and then 126 more ACs required repeated compound splits and 6 plus review passes. Recommend a machine-checkable D91 linter shipped with `verify-spec-outputs.sh` that flags ` and `, ` plus `, and multi-clause predicates in AC lines before a human reviewer spends passes on them.
2. **Corpus driver performance.** 39 files took about 12 minutes because each `uitap.py` invocation starts Python and runs `uiautomator dump`. Recommend a single persistent driver process or `uitap.py flow` batching per file, and exposing a `shell` step for `adb` staging. That could cut the same gate to under 4 minutes.
3. **Gate schema coupling.** The corpus runner and `corpus_gate.py` were written by the same worker but used different receipt key names, causing 20 false failures. Recommend generating the runner and evaluator from one shared schema constant, plus a `--selftest` that round-trips an emitted receipt through the evaluator.
4. **Host storage hygiene.** Emulator `/data` filled to 100 percent across runs, and the fresh AVD stalled at 768 MiB. TAM Stage 6b should document device storage checks (`adb shell df -h /data`), one-file-at-a-time staging for large corpora, and a rule to reuse a warm AVD rather than creating a cold one on a low-memory host.
5. **Flow files are part of the contract.** Three legacy flow files broke after D175 retired the system picker. Recommend a freeze-gate check that scans `spec/flows/*.json` labels against active AC text so retired UI copy cannot silently break Stage 7.
6. **Metering is still missing.** This host again exposed no token counter, so the cost table says "not metered". A per-session usage hook, even optional, would let future case studies answer the §11 cost model honestly.
7. **Physical device reporting.** The Tecno Spark 30C v1.0.1 install confirmation is still unclaimed. TAM should make field confirmation a tracked artifact with a screenshot or `adb` output rather than leaving it as prose.

## 9. Honest Open Loops

- 393 acceptance criteria are declared manual and await human sign-off on real SD cards, cloud providers, external edits, SQLite inspection, and accessibility hardware.
- All automated device runs used one Android 36 emulator, not a physical device.
- 20 mechanical ACs have declared `gate` fields and green gate receipts, but are still `kind: manual` in `ac-runner.py` because no Stage 7 flow file executes them. This is documented in D226.
- Token and API cost metering was unavailable.
- No no-method baseline exists.
- The APK is unminified because R8 exceeded 900 seconds on the low-memory host.
- Public release uses a locally generated self-signed certificate rather than Play App Signing. No store upload has been performed.
- AUD-14 live corpus evidence came from the local 39-file corpus on one emulator, not from a physical device with real SD and cloud providers.

## 10. Bottom Line for the Developer

The v1.1 extension was a harder run than v1.0.0 and TAM handled it. The method did not prevent defects, but it made every defect visible, attributable to a decision, tied to a gate or a written deferral, and captured with a receipt. Ten parallel workers, five stress lenses, two audit lenses, two design lenses, six cold review passes, and a 39-file device corpus gate produced a release whose evidence chain is stronger than its test suite alone.

The highest value mechanisms were the frozen interface artifact before fan-out, cold D91 enforcement, the independent security lens, and the real corpus gate. The highest frictions were repeated AC splitting, slow serial `uiautomator` driving, receipt schema drift, and host storage exhaustion. All four are addressable in a future method revision.

## What's next?
- Checkpoint: `9` · Next step: create the Locus Reader logo prompt for Gemini, as requested after the release.
- Gate / receipt: published v1.1.0 release, CI green on main and tag, downloaded APK checksum verified, 39 of 39 corpus gate PASS.
- Citations: (D217) (D222) (D226) (D227) (D228)
