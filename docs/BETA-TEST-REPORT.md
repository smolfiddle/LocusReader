# TAM Beta Test Report: Locus Reader End to End

Prepared by the participant as feedback for the TAM developer.
Project: Locus Reader, `github.com/smolfiddle/LocusReader`.
Run dates: 2026-12-25 23:56:56 +0800 to 2026-12-26 11:50 +0800.
Method version: 0.10.0. Pipeline: Stages 0 through 9, plus a full visual extension and two extra polish rounds after release readiness.

## 1. Executive Summary

TAM worked. It took a rough 19 KB concept document and produced a signed Android release with a 164-decision frozen contract, 176 single-claim acceptance criteria, 49 Flutter tests, 18 JVM tests, 8 passing black-box device flows, numbered screenshots, an 86-finding final spotlessness pass, green CI on the release tag, and a public GitHub release with verified checksums.

The strongest mechanisms were the forced-choice decision log, the cold review loop, the machine-checked spec verifiers, gate-check-ready findings, `ac-runner.py` coverage and execution, `PARTITION.json` plus `scope-check.py` for parallel build, and the discipline of distinguishing harness artifacts from application defects. Every one of those caught something real.

The biggest frictions were the cost of repeated re-freezing for visual taste work, the lack of token metering on this host, host memory and storage constraints during device acceptance, CI environment drift in a maintained GitHub Actions setup, and interface drift when five parallel UI workers consumed a shared component kit. All are fixable, and Section 8 gives concrete recommendations.

Verdict: recommended for solo builders who can own the gates. Do not treat it as low ceremony. It is a contract and evidence machine, and it pays for itself when the human keeps the gates honest.

## 2. Environment and Metering Honesty

| Item | Value |
|---|---|
| Host | Ubuntu 24.04.5 LTS x86_64, 7.4 GiB RAM, 2 GiB swap |
| Toolchain | Flutter 3.41.7 stable, Dart 3.11.5, Android SDK 36.1, Temurin JDK 17, Python 3 |
| Target | `Medium_Phone_API_36.1` AVD at 768 MiB RAM, Android 36.1 |
| Driver | `uitap.py` 0.10.1, `ac-runner.py`, `verify-spec-outputs.sh`, `spec-diff.py`, `gate-check.py`, `scope-check.py` |
| Git author | `smolfiddle <smolfiddle@localhost>` (rewritten locally from an initial placeholder before public push) |
| Requests and tokens | Not metered. Host exposes no per-stage token or request counter. This is an honest entry, not an estimate |
| Wall clock | About 11 hours 54 minutes from first interview to public release |
| No-method counterfactual | None. No timing comparison against building without TAM exists |
| Physical device | None. All black-box runs used one emulator AVD |
| Public repo | `https://github.com/smolfiddle/LocusReader` |
| Release | `https://github.com/smolfiddle/LocusReader/releases/tag/v1.0.0` |
| Green CI | Run `51892693957` on main, `51892485632` on tag `v1.0.0` |
| APK SHA-256 | `3f02e43b6904987461363bc6d85e089a4c9dd45176f562c55e91bd75bcb7e4c0`, verified by download from the published release |

## 3. Stage by Stage Experience

### Stage 0 and 1, Elicitation and Contract (34 min 18 s)

The seed was `idea.md`, a 376-line concept for a no-copy Android reader. The Scribe distilled settled facts as `INFERRED` (viewer not library, structural no-copy guarantee, two separated databases, three-tier pipeline, content-hash identity, four surfaces, explicit non-goals) and asked 30 forced-choice questions in Round 1 plus 9 in Round 2. Pure taste questions carried no default and forced an Oracle choice. The meter moved 94 percent to 100 percent.

A load-bearing research moment came when the Oracle asked whether Apache-2.0 was viable. Web research showed MuPDF is AGPL-3.0 or commercial, Junrar ships the UnRAR license with the restriction that its code may not be used to develop a RAR compatible archiver, Commons Compress is Apache-2.0, and Pdfium is BSD-3-Clause and Apache-2.0. That single question changed D53 and D62, replaced MuPDF with Pdfium, and made the third-party notice asset a contract requirement. This is the kind of decision TAM surfaces early instead of shipping a legal trap.

The cold review loop ran six passes over a fresh reviewer session. It found 43 findings (6 blockers, 12 majors in pass 1, then 2 blockers and 5 majors, then 2 blockers and 4 majors, then 1 blocker and 4 majors, then 1 major, then clean). Examples that would have shipped otherwise: `library.db` rows written before archive validation, a 120 s picker timeout discarding valid results, `FPDF_GetPageSizeByIndex` declared with `int*` instead of `double*`, Android's XML parser rejecting `disallow-doctype-decl` and breaking every EPUB, and AC-72 still asserting system-follow after dark became the default. Six passes felt expensive at the time, and every pass earned its cost.

Freeze gate: FROZEN revision 6, D1 to D94, 124 single-claim ACs, 0 OPEN, `verify-spec-outputs.sh` PASS and `spec-diff.py` PASS.

### Stage 2, One Shot Build (1 h 24 min 59 s)

The parallel build lane was used. The harness created the Flutter skeleton, pinned shared interfaces (`LocusChannel.kt`, `SeekableSource.kt`, `lib/core/contracts.dart`, `lib/core/theme.dart`), published `PARTITION.json` and `tool/work-order.md`, made a baseline commit, and fanned out 8 proposers with disjoint write scopes (A through H). `scope-check.py` verified 58 scoped paths uniquely owned and 8 harness-owned shared edits.

Two integration defects taught the value of serial integration. First, a Dart `final class OpenResult` could not be type-promoted by an `is HasInitialPageIndex` check, caught only by the release AOT compiler. Second, Flutter's generated `android/app/src/debug/AndroidManifest.xml` and profile manifest injected `android.permission.INTERNET` for hot reload, breaking AC-49 until both were cleaned. `aapt dump permissions` became a gate receipt, not an afterthought.

`tool/sweep.sh` PASS 7 gates. 17 Flutter plus 17 JVM tests. Local commit, no push.

### Stage 3 and 4, Hiccup Triage and Audit Swarm (about 45 min)

Three read-only audit lenses (correctness, security axis, docs coherence) produced 34 findings, `gate-check.py` PASS, 31 fixed by 4 parallel workers and 3 deferred with recorded rationale. Notable catches: `ChunkWriter` hashing a partial `ChunkResolver` prefix as `books.id`, a global `watcherGeneration` cancelling another Tier 3 session's backfill, an unbounded `ByteArrayOutputStream` in CBR extraction that could OOM on a bomb, a missing bounds and exception check in the Pdfium JNI callback, and `takePersistableUriPermission` failure still persisting a dead tree URI.

Amendments D96 and D97 were required because the APK shipped `libmodpdfium.so`, not `libpdfium.so`, and the §5 diagram named renderer classes that did not exist. Both were cited through `spec-diff.py`, not silently edited.

### Stage 5, Design Swarm and Polish (about 28 min)

Two deconflicted read-only lenses (UX only and visual craft only) returned 29 findings. 26 were fixed by 3 parallel polish workers. This stage also produced the first real accessibility regression from our own earlier fix: `Semantics(button: true)` plus `ExcludeSemantics` removed the child tap action, so TalkBack could focus controls but not activate them. Adding `onTap` and writing a `SemanticsAction.tap` test closed it. Serif fallback typography, night splash color, EPUB WebView theme injection, and sepia outline contrast all came from this swarm.

### Stage 6, 6b, and 7, Package, Tooling Bind, and Target Test

The locally signed v2 release APK had no `INTERNET` permission and byte-identical notices parity. `uitap.py selftest` gave 156 checks, `ac-runner.py selftest` gave 15, `scope-check.py selftest` gave 19.

First emulator attempt was SIGKILLed with exit 137 and a QEMU main loop hang on a 7.4 GiB host with 1.8 GiB free. D98 recorded an honest host-capacity waiver. The user then asked to retry with the driver. Killing roughly ten leaked `flutter_tester` processes freed about 1.2 GiB, and a 768 MiB AVD booted in 36 s. `ac-runner.py run spec` passed 8 of 8 mapped flows. Deterministic TXT, CBZ, EPUB, and PDF fixtures were opened through `ACTION_OPEN_DOCUMENT` and rendered in place with numbered `uitap.py shot` receipts.

Device testing found three defects no unit test had caught. The 120 s picker timeout discarded a valid `onActivityResult` that arrived 20 ms late during DocumentsUI navigation (raised to 600 s). Android's XML parser rejected the Apache `disallow-doctype-decl` feature, so SEC-07's fail-closed XXE check blocked every EPUB (replaced with content-level DOCTYPE and ENTITY rejection plus probed parser features). `FPDF_GetPageSizeByIndex` wrote `double*` into `int*` stack variables, so PDF page measurement failed (fixed the native ABI). D99 superseded D98 with executed evidence.

### Visual Extension, Stages 0/1 through 8 (about 8 h 43 min)

The user then asked for dark mode as default with light still toggleable, plus a nostalgic 1990s and Frutiger Aero inspired minimalism, and explicitly requested many interview questions. Research grounded the vocabulary. Frutiger Aero is 2004 to 2013 glossy glass, aqua, bokeh, humanist sans, and skeuomorphic depth. 1990s Mac OS Platinum is 1 px bevels, pinstripes, lavender accent, restraint.

Round 1 asked 28 forced-choice questions. Several aesthetic questions were pure preference with no expert default, as TAM requires. The Oracle chose fusion and delegated remaining choices with the instruction to align with earlier decisions. Round 2 asked 15 questions to turn fusion into exact tokens and resolve delegations. D100 to D144 were logged, with an explicit halt-and-resolve decision D144 reconciling Platinum-first's lavender example against the user's configurable ice-silver accent.

The UI amendment went through two cold review passes that found 2 blockers and 5 majors, then 1 blocker and 3 majors, then 1 missed AC-72 replacement. Total spec growth for this amendment was D100 to D159, plus 52 new ACs. Five parallel UI workers (U2 to U6) built the chrome kit, Picker, Reader, Settings, and controller plus tests and docs.

Stage 8 polish followed the user's feedback that sample text looked too close to the back button. Two screenshot audit lenses produced 35 findings, and 3 workers (P1 to P3) applied generous breathing room, shared toolbar-height constants, an aligned 3 by 48 dp toolbar grid, 24 dp framed progress, and a calmer 16 sp line height 1.55 serif face.

### Final Spotlessness Pass (about 34 min)

The user asked for a whole UI and UX diagnosis. Five read-only lenses (spacing geometry, typography tokens, UX states, accessibility, code and docs hygiene) returned 86 findings, including one accessibility blocker: TalkBack had no action to turn pages. Five parallel fix workers (F1 to F5) closed all 86. Highlights: TalkBack `Previous page`, `Next page`, and `Show reader controls` actions, single-border `BevelFrame`, `accentOnHeader` actually wired, 20/18/16/13 sp scale via `LocusChromeMetrics`, WCAG AA switch and header state contrast, square bevel dialogs, non-dismissible reload dialog with proper cancellation, dead-code removal, no finding-ID changelog comments, stale docs and ADR ranges fixed, and third-party notice parity restored.

### Stage 9, Release and Post Release Fixes

Version bumped to 1.0.0 plus build 2. Tag `v1.0.0` pushed to `github.com/smolfiddle/LocusReader` after the Oracle explicitly authorized public push. GitHub Release published with description, topics, signed APK, `SHA256SUMS`, and a 2.4 MB evidence zip. Downloaded APK SHA-256 matched `SHA256SUMS`.

Two CI failures were discovered only after push, and fixed. `android-actions/setup-android@v3` failed because the deprecated `sdkmanager tools` package no longer exists on GitHub runners. Flutter's generated `android/.gitignore` ignored `gradlew` and `gradle-wrapper.jar`, causing exit 127 in CI. Both were fixed, README screenshots were added with a narrow `docs/images/` allowlist in the binary-fixture guard, CI went green on main and the tag was moved to the green commit. D164 recorded the Oracle override and the release.

## 4. Subagent Topology and Context Discipline

Distinct subagent sessions in this run: about 43.

| Phase | Topology | Sessions |
|---|---|---|
| Stage 0/1 initial | 1 cold reviewer, 6 sequential passes | 1 |
| Stage 2 parallel build | 8 disjoint-scope proposers plus 2 follow-ups | 10 |
| Stage 4 audit | 3 read-only lenses plus 4 fix workers | 7 |
| Stage 5 design | 2 read-only lenses plus 3 polish workers | 5 |
| Stage 6b/7 mapping | 1 acceptance flow mapper | 1 |
| UI extension spec | 1 cold reviewer, 3 passes | 1 |
| UI extension build | 5 disjoint-scope proposers (U2 to U6) | 5 |
| Stage 8 spacing polish | 2 screenshot lenses plus 3 polish workers | 5 |
| Final spotlessness | 5 diagnostic lenses plus 5 fix workers | 10 |

The Context Law held. Cold reviewers were fresh sessions with only the spec and decision log. Build and fix work ran in the grounded main context with serial integration. Shared surfaces were harness-owned, with one writer per file at any time. Scope violations were zero.

## 5. Contract and Evidence Ledger

| Artifact | Value |
|---|---|
| Spec | `spec/spec.md`, FROZEN revision 19, D1 to D164, 0 OPEN, 176 single-claim ACs, 223 normative statements traced |
| Decision log | `spec/decisions.md`, 164 append-only entries, completeness 100 percent |
| Cold review ledger | `spec/review-findings.md`, 43 initial findings, 5 UI amendment findings, all adjudicated |
| Audit ledger | `spec/audit-findings.md`, 34 findings, 3 deferrals with rationale, `gate-check.py` PASS |
| Design ledger | `spec/design-findings.md`, 29 findings, 3 deferrals, `gate-check.py` PASS |
| Final diagnosis ledger | `spec/final-diagnosis.md`, 86 findings, all closed |
| Acceptance mapping | `spec/acceptance-flows.json`, 176 of 176 covered, 8 flows plus 168 manual declarations |
| Build time log | `docs/BUILD-TIME.md` and `evidence/build-times.json`, wall clock per phase, tokens not metered |
| Release notes | `docs/RELEASE-NOTES.md`, `docs/RELEASE-CANDIDATE.md`, `docs/RELEASE-MANIFEST.json` in the release bundle |
| Screenshots | `docs/images/01-picker.png`, `02-settings.png`, `03-reader.png` in README, full numbered series 01 to 20 in the evidence zip |

## 6. Failure Taxonomy Observed

| Method §7 class | Real instance here | Caught by | Mitigation that worked |
|---|---|---|---|
| Omission | Picker 120 s timeout discarding valid SAF result | Stage 7 device run | Raise bound, log `onActivityResult`, add deterministic repro |
| Concurrency or race | Global watcher generation cancelling another Tier 3 backfill | Audit swarm | Per-session generation map |
| Over-strict validation | Android XML parser feature failure blocking every EPUB | Stage 7 device run | Content-level DTD rejection plus probed features |
| Labeling or UX drift | Stale theme docs after dark default | Docs coherence lens | Decision-linked doc update |
| Gesture over-trigger | Velocity threshold blocking slow deliberate swipe | Design swarm | Remove threshold |
| Layout occlusion | Toolbar to text clearance only 14 dp | Screenshot spacing lens | Shared toolbar-height constant plus 20 dp extra |
| Harness complacency | Test disposal in `addTearDown` after end-of-test semantics check | Widget test run | Dispose inside test body, check real semantics tree |
| Context loss on long tasks | Cross-worker interface drift in parallel UI build | Serial integration | Frozen interface signatures plus harness-only shared surfaces |
| Environment OOM | AVD SIGKILL 137, Gradle 8 GB cap on 7.4 GiB host | Build and CI logs | Cap Gradle to 1024 MiB, AVD to 768 MiB, kill leaked `flutter_tester`, serialize |
| Stale source metadata | Stale commit hashes, ADR ranges, "persistence not wired" comments | Final hygiene lens | Refresh hashes after history rewrite, decision-linked doc pass |

New classes worth adding to the taxonomy:

- Cross-layer ABI mismatch. `FPDF_GetPageSizeByIndex` `double*` versus `int*` compiled cleanly in C++ and only failed at runtime on device.
- Dependency license drift. AGPL MuPDF versus Apache-2.0 goal, and UnRAR notice obligations, surfaced during interview only because the Oracle asked.
- CI environment drift. Maintained GitHub runner removed a deprecated SDK manager package, and generated `.gitignore` hid the Gradle wrapper.
- AVD storage exhaustion. 94 percent full `/data` caused `INSTALL_FAILED_INSUFFICIENT_STORAGE` on `-r` install, resolved by uninstalling only the app under test, never wiping user data.
- Amendment citation drift. Two freeze amendments left stale baseline AC-72 and renderer names in §5 and §7, caught only by cold review of the amendment.

## 7. What Worked Well

1. Forced-choice rounds with exactly one expert default separated craft from taste. The 43-question initial interview plus 43-question visual interview produced decisions that a human can audit line by line.
2. The Freeze Gate is load bearing. `verify-spec-outputs.sh` and `spec-diff.py` refused dangling citations and uncited amendments until fixed. No build started from a draft.
3. Six cold review passes on a fresh reviewer were expensive but caught 43 defects, including four blockers in pass 1 alone. Reusing the same reviewer session for disposition worked better than spawning new ones.
4. Gate-check-ready table shape demanded in the swarm brief avoided prose reformatting and made `gate-check.py` a real enforcement step.
5. `ac-runner.py coverage` plus `run` gave mechanical AC accounting. 176 of 176 mapped and 8 of 8 flows executed with verified evidence directories.
6. `PARTITION.json` and `scope-check.py` made 8 and then 5 parallel workers safe. Every path had one owner, and serial integration kept the host stable.
7. "Distinguish harness artifacts from app defects" saved us repeatedly. The first VIEW intent rejection was a shell URI permission artifact, not an app bug. The stale `onActivityResult` and EPUB XXE failures were real app defects.
8. The device driver contract paid off. `uitap.py` accessibility labels drove real flows, and numbered shots made the visual critique concrete.

## 8. Friction and Recommendations to the TAM Developer

1. **Metering gap.** The host exposed no token or request counter, so the mandatory cost table has "not metered" for every phase. TAM §13 still owes a fully metered independent case study. Add an optional lightweight harness hook that reads session usage if the host exposes it, and keep "not metered" as an explicit first class value.
2. **Amendment ceremony for visual taste.** Changing colors and spacing triggered a full Stage 0/1 interview, 60 new decisions, 52 new ACs, two cold review passes, and three freeze re-seals. That rigor is right for behavior and data contracts, but heavy for pure aesthetics. Recommend a named "visual token amendment" lane that freezes tokens and contrast math with fewer ACs while keeping the same verifier and cold review.
3. **Parallel build needs frozen interfaces before fan out.** Five UI workers consuming a shared `lib/core/chrome.dart` kit had transient compile mismatches until the harness froze exact constructor signatures in every brief. Add a preflight check that asserts named API symbols exist before workers start.
4. **Spec self contradiction across amendments.** D100 dark default versus D25 system default, D131 lavender example versus configurable accent, and AC-72 stale text required explicit reconciliation decisions. `spec-diff.py --since` checked citations, not semantic conflict with prior normative lines. A cold review of every amendment caught them, but an automated "supersedes" declaration in the decision log format would help.
5. **Low-memory host guidance.** TAM mentions stopping Gradle daemons, but not killing leaked `flutter_tester` processes or sizing AVD RAM. Add a short host hygiene checklist to Stage 6b. On a 7.4 GiB machine, Gradle 1024 MiB plus a 768 MiB AVD plus serialized runs was the stable configuration.
6. **CI template maintenance.** The generated Android project's `.gitignore` hid the Gradle wrapper, and `android-actions/setup-android@v3` broke on current runners. TAM's CI gate should include a smoke run on a hosted runner during Stage 6, not only at Stage 9, so environment drift is caught before public release.
7. **Stage 3 hands on use is hard to delegate.** The human must feel the app, and an agent can only emulate that with a driver. Our first "hands on" stage was effectively a harness smoke. The method should state explicitly that emulator driver runs substitute imperfectly for human feel, and record that as an open loop rather than calling Stage 3 complete.
8. **Auto accept discipline.** `gate-check.py` is useful but depends on the gate matrix. Our security lens produced findings whose class had no independent gate, so we fixed them instead of auto accepting. That is the Gate Law working. Keep refusing auto accept on class coverage alone.
9. **Open loop retirement.** This run gives data points on three TAM §13 open loops: the parallel build lane was exercised with 8 plus 5 workers and 0 scope violations, the security axis was piloted as a dedicated audit lens and caught real issues, and physical device acceptance is still only one AVD with 168 manual ACs. Metering remains unavailable on this host.

## 9. Honest Open Loops

- 168 acceptance criteria are declared manual and await human sign off on real SD cards, cloud providers, external edits, SQLite inspection, and accessibility hardware.
- All device runs used one Android 36 emulator, not a physical device.
- Token and API cost metering was unavailable.
- No no-method baseline exists, so TAM's marginal cost in this run is not compared with ad hoc development.
- The release APK is unminified because R8 exceeded 900 s on this host. Debug signing identity is used for the local candidate, recorded in `docs/RELEASE-CANDIDATE.md`.
- No fuzz corpus was run against PDF, EPUB, or CBR parsers beyond deterministic generated fixtures and bounded validation.
- Three audit and design findings were explicitly deferred with written rationale in `spec/audit-findings.md` and `spec/design-findings.md`.

## 10. Bottom Line for the Developer

TAM's core claim held under a long, messy, real run with a hostile low memory host, an Android native bridge, a visual redesign mid stream, and a public release. The method did not prevent defects. It made every defect visible, attributable to a decision, tied to an independent gate or an explicit fix, and recorded with a receipt. The price was real ceremony and wall clock time, roughly 12 hours of agent run time plus 43 subagent sessions. The highest value addition was the frozen decision log plus cold review loop. The highest friction was re-freezing for visual iteration and the absence of token metering. Both are worth addressing in the next method revision.
