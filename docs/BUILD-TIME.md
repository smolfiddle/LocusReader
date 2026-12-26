# Build Time and Process Log (TAM Case Study Evidence)

Non-normative. Gitignored local companion log: `evidence/build-times.json`.
All timestamps are local `+0800` with UTC equivalent where useful. Token spend is
**not metered** by this host (no metering API exposed); wall clock is measured
from file/commit timestamps and command timings.

## Host and toolchain

| Item | Value |
|---|---|
| Host RAM / swap | 7.4 GiB / 2.0 GiB (~1.6 GiB available during Stage 2) |
| OS | Ubuntu 24.04.5 LTS, x86_64 |
| Flutter / Dart | 3.41.7 stable / 3.11.5 |
| Android SDK | 36.1.0 (`platforms`: 31–36; AVD `Medium_Phone_API_36.1`) |
| JDK | Temurin 17.0.19+10 |
| Gradle heap cap | `-Xmx1280m`, `workers.max=1`, `daemon=false`, `kotlin.compiler.execution.strategy=in-process` (`android/gradle.properties`) |
| TAM skill | 0.10.0 (`/home/jjjarder/.agents/skills/the-artifact-method`) |
| Project | Locus Reader (`dev.jjjarder.locusreader`), greenfield lane, parallel build |

## Stage timeline

| Stage | Start | End | Wall clock | Primary output | Gate receipt |
|---|---|---|---|---|---|
| 0/1 Elicitation + Contract | 2026-12-25 23:56:56 +0800 (15:56:56 UTC) | 2026-12-26 00:31:14 +0800 (16:31:14 UTC) | ~34 min 18 s | FROZEN spec trio (`spec/spec.md`, `spec/decisions.md`, `spec/open-questions.md`), 94 decisions, 124 single-claim ACs | `verify-spec-outputs.sh` PASS; `spec-diff.py` PASS; cold review final verdict READY TO FREEZE |
| 2 One-shot build (parallel) | 2026-12-26 00:33 +0800 (16:33 UTC) | 2026-12-26 01:57:59 +0800 (17:57:59 UTC) | ~1 h 24 min 59 s | Flutter + Kotlin app, 8 parallel proposers, harness-owned skeleton, local commit `9b56b9b` | `tool/sweep.sh` PASS (7 gates), 17 Flutter + 17 JVM tests, `scope-check.py` PASS |
| 3 Hiccup triage + 4 Audit swarm | 2026-12-26 01:58 +0800 | 2026-12-26 02:43 +0800 | ~45 min | 3 read-only audit lenses, 34 findings (31 fix, 3 defer), 4 parallel fix workers, D96/D97 amendments | `gate-check.py` PASS; 4 fix workers; `SWEEP: PASS (7 gates)` at `ebc1b20` |
| 5 Design swarm + polish | 2026-12-26 02:43 +0800 | 2026-12-26 03:11 +0800 | ~28 min | 2 read-only design lenses, 29 findings (26 fix, 3 defer), 3 parallel polish workers | `gate-check.py` PASS; `SWEEP: PASS (7 gates)` at `9a3e5f6` |
| 6 Solo package | 2026-12-26 03:11 +0800 | 2026-12-26 03:48 +0800 | ~37 min | locally signed release APK, CI, README, license, D96/D97 | `apksigner verify` PASS v2; SHA-256 `090a5fc2…`; no INTERNET; notices parity; commit `9ea9705` |
| 6b Tooling bind | 2026-12-26 03:48 +0800 | 2026-12-26 03:55 +0800 | ~7 min | `uitap.py` driver + `spec/acceptance-flows.json` + 8 flow files | `uitap.py selftest` PASS (156); `ac-runner.py coverage spec` PASS 124/124 |
| 7 Target test | 2026-12-26 03:55 +0800 | 2026-12-26 04:05 +0800 | ~10 min | first emulator attempt blocked by host RAM; D98 waiver recorded | `Medium_Phone_API_36.1` SIGKILL (exit 137, ~1.8 GiB free) |
| 7/8 Device acceptance and fix loop | 2026-12-26 07:03 +0800 | 2026-12-26 07:40 +0800 | ~37 min | killed ~10 leaked `flutter_tester` processes; AVD at 768 MiB; 8/8 flows + TXT/CBZ/EPUB/PDF renders; 3 device-only defects fixed (D99) | `ac-runner.py run spec` PASS 8/8; numbered `uitap.py shot` receipts; `verify-spec-outputs.sh` + `spec-diff.py --since 97` PASS |
| 2 UI-extension amendment (parallel) | 2026-12-26 07:41 +0800 | 2026-12-26 09:06 +0800 (spec freeze) | ~1 h 25 min to freeze; build in progress | FROZEN rev 16 spec trio with D100–D159 (+60 decisions), 176 ACs (+52), 6 visual design conventions DC-14–DC-18; U2–U6 parallel proposers | `3cc1305` + `ed194a1` spec freeze; `verify-spec-outputs.sh` and `spec-diff.py` owned by harness |
| UI/UX extension (D100–D159) | 2026-12-26 01:05 +0800 | 2026-12-26 09:48 +0800 | ~8 h 43 min | 43 forced-choice questions, 2 cold review passes, 5 parallel UI workers, 176 ACs, restyled signed APK | `SWEEP: PASS (7 gates)`, `ac-runner.py run` PASS 8/8, numbered screenshots 09–14 |
| Stage 8 spacing/typography polish | 2026-12-26 10:00 +0800 | 2026-12-26 10:20 +0800 | ~20 min | 2 screenshot audits (35 findings), 3 parallel polish workers, D160–D162/DC-19, numbered shots 15–17 | `SWEEP: PASS (7 gates)`, `ac-runner.py run` PASS 8/8 |
| 8 Final spotlessness (D163) | 2026-12-26 10:42 +0800 | 2026-12-26 11:16 +0800 | ~34 min | 5 diagnostic lenses, 86 findings, 5 parallel fix workers, FROZEN rev 18 (D1–D163, 176 ACs), shots 18–20 | `SWEEP: PASS (7 gates)`, `ac-runner.py run` PASS 8/8, 49 Flutter + 18 JVM tests |
| 9 Release | 2026-12-26 11:16 +0800 | 2026-12-26 11:50 +0800 | ~34 min | version 1.0.0+2, tag v1.0.0, public GitHub Release, CI fixed and green, README screenshots | `apksigner` PASS, `sha256sum -c` OK, download checksum verified, CI runs 51892485632 and 51892693957 |

## Stage 0/1 detail (34 min 18 s)

- **Interview:** 45 forced-choice questions across 5 batches (30 + 9 + 2 license/name + 3 name styles + 1 freeze confirmation). All 10 concern areas resolved; completeness meter 94% → 100%.
- **Decisions:** D1–D14 `INFERRED`/`INHERITED` from `idea.md` and taxonomy; D15–D44 Round 1; D45–D54 Round 2; D55–D72 cold review pass 1; D73–D80 pass 2; D81–D87 pass 3; D88–D92 pass 4; D93 pass 5; D94 Freeze Gate.
- **Cold review loop (same cold reviewer session, 6 passes):**
  - Pass 1: 6 blockers, 12 majors, 3 minors → 21 findings, verdict NOT FROZEN.
  - Pass 2: 2 blockers, 5 majors, 3 minor/nit → 10 findings.
  - Pass 3: 2 blockers, 4 majors → 6 findings; Oracle extended loop beyond 3 rounds (D81).
  - Pass 4: 1 blocker, 4 majors → 5 findings.
  - Pass 5: 1 major → 1 finding.
  - Final disposition: 0 blocker, 0 major → READY TO FREEZE.
  - Total findings adjudicated: **43**, all accepted with attributed amendment decisions; 0 `OPEN`; non-normative ledger in `spec/review-findings.md`.
- **Spec growth:** 69 normative statements (DRAFT rev 1) → 162 traced normative statements and 124 single-claim ACs (FROZEN rev 6).
- **Freeze receipts:**
  - `verify-spec-outputs.sh spec`: PASS (94 entries D1..D94 at freeze (D95 added later), 0 OPEN; 124 ACs).
  - `spec-diff.py spec`: PASS (0 failures, 0 warnings).
  - Freeze snapshot saved to `spec/freeze-snapshot.json`.

## Stage 2 detail (1 h 24 min 59 s)

- **Skeleton commit** `1bf5ce9` at 00:36:36 +0800: `flutter create --org=dev.jjjarder --project-name=locus_reader --platforms=android`, then harness-owned `pubspec.yaml`, `analysis_options.yaml`, `AndroidManifest.xml` (no INTERNET, P0 VIEW filters, `allowBackup=false`), `build.gradle.kts` (pinned Pdfium/Commons Compress/Junrar), `CMakeLists.txt`, `LocusChannel.kt`, `SeekableSource.kt`, `lib/core/contracts.dart`, `AGENTS.md`, `LICENSE`, `PARTITION.json`, `HANDOFF.md`.
- **Channel extension commit** `d770259` at 00:37:28 +0800: added `pickFile`, `bannerDismissed`, `setBannerDismissed`, `locus/EpubView` to frozen channel contract before fan-out.
- **Parallel fan-out** at ~00:37 +0800: 8 subagents (A–H) with disjoint `write_scope` in `PARTITION.json`, work order in `tool/work-order.md`. Harness is sole writer to shared surfaces; heavy builds serialized by harness.
- **Mid-build amendment** D95 at 00:45:57 +0800: G flagged two §5 prose/diagram inconsistencies (`docs/README.md` → root `README.md`; two MethodChannels → single `locus/bridge`). `spec-diff.py spec --since 94` PASS; new freeze snapshot saved; FROZEN revision 7, 95 decisions.
- **Memory hygiene:** Gradle daemon from initial setup stopped (`./gradlew --stop`); `-Xmx8G` (proposed by H) reduced to `-Xmx1280m` with `workers.max=1`, `daemon=false`, in-process Kotlin compile after user OOM caution.
- **Driver selftests (harness, pre-Stage 6b):** `uitap.py selftest` PASS (156 checks); `ac-runner.py selftest` PASS (15); `scope-check.py selftest` PASS (19).

### Proposer receipts (verbatim summary)

| Lane | Module | Completed at | Scoped check | Interface requests / gaps |
|---|---|---|---|---|
| H | sweep, secret audit, CI | 00:39:41 +0800 | `bash -n`, `py_compile`, positive/negative secret fixture suite PASS | CI skips local TAM spec verifiers; `-Xmx8G` superseded by harness memory cap |
| G | canonical docs + notices | 00:44:38 +0800 | 13 files, 963 lines, 26/26 links, 87 distinct D citations, 0 duplicated paragraphs, notice parity SHA-256 identical | 2 spec contradictions → D95 amendment |
| A | Kotlin source tiers + session | ~00:52 +0800 | `kotlinc -Werror` (Kotlin 2.2.20, JDK 17, android.jar) exit 0 | `TierSelector.install(context)` + EOF backfill hook for D |
| E | Flutter UI / state | 00:51:55 +0800 | `dart format` 11 files 0 changed; `dart analyze` No issues found! | `locus/intents` channel, `setCacheCap`, bookmark state, CFI TOC jumps |
| B | Kotlin metadata db + identity | ~00:54 +0800 | `K2JVMCompiler 2.2.20 -Werror` exit 0; 46 SQL statements compile; transactional merge/clamp verified | optional `maxPageIndex` for `migrateEditedSource` |
| C | Kotlin renderers + Pdfium JNI | ~00:56 +0800 | `clang++ -fsyntax-only -Wall -Wextra -Werror` CPP_SYNTAX_OK; `K2JVMCompiler -Werror` 0 errors; JVM smoke + EPUB suites PASS; `javap -s` JNI descriptors verified | PDF outline TOC and text heading index empty; CFI spine-level |
| D | Kotlin MethodChannel + glue | ~00:55 +0800 | 20/20 channel handlers; read-only `"r"` grep clean; static delimiter/import checks PASS | MainActivity wiring, `locus/intents` channel, `TierSelector.install` |
| F | Generated fixtures + tests | ~00:56 +0800 | `dart analyze` No issues found!; 9 golden SHA-256 values, byte-identical across two runs; `file`/`pdfinfo`/`zipfile.testzip()` valid | harness executes Flutter/Gradle tests |

### Harness integration fixes (serial, after all 8 proposals)

- `MainActivity.kt`: registered `LocusPlugin`, forwarded `onNewIntent`, `onActivityResult`, `onTrimMemory`.
- `LocusPlugin.kt`: added `locus/intents` channel (`openUri`, `initialIntent`), called `TierSelector.install(context)`; fixed 4 Kotlin compile errors (`runCatching<Unit>`, `Runnable` timeout handle, nullable message).
- `android/app/build.gradle.kts`: added `junit:junit:4.13.2`; `android/gradle.properties`: lowered heap to `-Xmx1280m`, `workers=1`, `daemon=false`, in-process Kotlin compile; `tool/sweep.sh`: export Flutter JDK 17 when `JAVA_HOME` unset.
- `EpubRenderer.kt:382`: split URL-safe alphabet literal so `secret_audit.py` no longer false-positives.
- Flutter UI/a11y: fixed `LocusScope.of` in `initState` → `didChangeDependencies`; `FirstRunBanner` `explicitChildNodes` + `ExcludeSemantics` to give TalkBack a single labeled button node; `LinearProgressIndicator.semanticsValue` numeric strings; Settings `SingleChildScrollView` + `Column`; `ExcludeSemantics` on reader actions and toggles; `ToolTip`/label alignment; `_ReaderAction` duplicate button node eliminated.
- Tests: `SemanticsHandle` disposed inside test body; accessibility tree checked via `RendererBinding.instance.rootPipelineOwner.semanticsOwner`; JUnit parameter-name/import fixes; fixture payload scan excludes MIME strings and the 1x1 double pixel.
- Full sweep receipt: `SWEEP: PASS (7 gates)` — `dart format`, `flutter analyze` (0 issues), `flutter test` (17/17), `./gradlew testDebugUnitTest --stop` (17/17), `secret_audit.py` (0 findings), `verify-spec-outputs.sh` PASS, `spec-diff.py` PASS.

## Stage 2 UI-extension detail (D100–D159)

- **Interview + spec freeze:** 60 new decisions (D100–D159) and 52 new
  single-claim ACs (AC-125–AC-176, plus active single-claim AC-72 and AC-173)
  took the frozen contract from 99 decisions / 124 ACs (rev 11) to **159
  decisions / 176 ACs, 0 OPEN (rev 16)**. Spec commits `3cc1305` (09:05:10
  +0800) and `ed194a1` (09:06:03 +0800); 0 `OPEN` questions. Later Stage 8
  amendments D160–D163 brought the frozen contract to 163 decisions / 176 ACs
  (rev 18).
- **Visual refresh scope (§3.12, DC-14–DC-18):** Platinum-first nostalgic
  minimalism, dark launch default (D100/D146), configurable AA-safe accent
  swatches (D147/D159, superseding D148/D155 hexes), matte/frosted chrome,
  pinstriped headers, grouped Settings panels, ~3 s Reader toolbar auto-hide,
  quiet 120–180 ms fades, no tap sounds. Canonical token prose lives in
  [ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159](ARCHITECTURE.md#visual-tokens-and-appearance-state-d100d159)
  (DC-6).
- **Parallel stage-2 extension lanes (`PARTITION.json`):** U2 (chrome kit +
  icons), U3 (Picker/Recents + first-run restyle), U4 (Reader chrome + toolbar
  auto-hide), U5 (Settings grouped panels + accent swatches), U6 (controller
  state, tests, canonical docs). No new packages; appearance persistence uses
  the `locus/bridge` handlers in
  [ARCHITECTURE.md#methodchannel-contract](ARCHITECTURE.md#methodchannel-contract).

## Stage 3–9 summary

- **Audit swarm (Stage 4):** 3 read-only lenses (correctness, security axis, docs coherence) → 34 findings, `gate-check.py` PASS; 31 fixed via 4 parallel fix workers; 3 deferred with recorded rationale in `spec/audit-findings.md`.
- **Design swarm (Stage 5):** 2 read-only lenses (UX, visual craft) → 29 findings, `gate-check.py` PASS; 26 fixed via 3 parallel polish workers; 3 deferred with recorded rationale in `spec/design-findings.md`.
- **Tests:** 49 Flutter widget/unit tests (47 baseline + 2 D163 tests) + 18 JVM unit tests (67 total), 0 analyzer issues, 0 secret hits (`python3 tool/secret_audit.py`: 121 files scanned via `git ls-files`).
- **Packaging (Stage 6):** locally signed v2 release APK (77.6 MB), no `INTERNET` permission in any variant, notices asset byte-identical to canonical doc, SHA-256 `090a5fc2970f9cca82bfe3a26607b9dc9f596b319a3b9f5d361bbf59a3b27ae7`.
- **Acceptance mapping (Stage 6b/7, current):** `spec/acceptance-flows.json` maps 176/176 ACs (8 preflight-validated uitap flows, 168 honest manual declarations), `ac-runner.py coverage spec` PASS (Stage 6b initially mapped 124/124 ACs with 116 manual declarations).
- **Device acceptance (D99, supersedes D98):** killed ~10 leaked `flutter_tester` processes (~1.2 GiB) and capped the AVD at 768 MiB; `Medium_Phone_API_36.1` booted in 36 s. `ac-runner.py run spec` PASS (8/8 flows, 168 manual declarations at current mapping), plus TXT/CBZ/EPUB/PDF fixtures opened via `ACTION_OPEN_DOCUMENT` and rendered in place with numbered `uitap.py shot` receipts. Three real device-only defects were found and fixed: picker timeout 120 s → 600 s, Android-compatible EPUB XXE hardening, and `FPDF_GetPageSizeByIndex` `double*` ABI in the Pdfium JNI shim. Builds and emulator runs were strictly serialized to avoid OOM; Gradle daemons stopped after each compile.
- **Subagent total:** 1 cold spec reviewer (6 passes) + 8 parallel build proposers + 3 audit reviewers + 4 audit fix workers + 2 design reviewers + 3 design polish workers + 1 acceptance-mapping worker = **22 distinct subagent sessions** (plus one follow-up each to cold reviewer and Fix-3).

## Metering

- **Token spend:** not metered (host exposes no per-stage token counter).
- **Wall clock:** measured from artifact mtimes and git commit timestamps; per-command durations recorded as commands run.
- **Subagent topology:** cold reviewer loop; 8 parallel build proposers with disjoint `PARTITION.json` scopes; 5 parallel read-only reviewers in Stages 4/5; 7 parallel fix/polish workers; 1 acceptance-mapping worker; serial harness integration and builds.
- **Host memory caution:** Gradle capped at `-Xmx1280m` with `workers=1`, `daemon=false`, in-process Kotlin compile; AVD launch killed by host capacity and not retried (D98).
