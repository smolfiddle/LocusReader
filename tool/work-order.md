# Stage 2 Parallel Build Work Order (greenfield)

Contract: `spec/spec.md` FROZEN revision 18 (D1–D163, 176 ACs). Machine-readable
scopes: `PARTITION.json`. Harness is the sole writer to shared surfaces:
`pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `AndroidManifest.xml`,
`build.gradle.kts`, `CMakeLists.txt`, `MainActivity.kt`, `lib/core/contracts.dart`,
`LocusChannel.kt`, `SeekableSource.kt`, `AGENTS.md`, `LICENSE`, `PARTITION.json`,
`HANDOFF.md`, and `spec/`.

| Subagent | Module | Write scope | May read | Interfaces consumed | Baseline |
|---|---|---|---|---|---|
| A | Kotlin source tiers + session buffer | `source/**`, `session/**` | spec, AGENTS, channel | `SeekableSource.kt` | `7482899` |
| B | Kotlin metadata db + identity | `meta/**` | spec, AGENTS, channel | `LocusChannel.kt` | `7482899` |
| C | Kotlin renderers + Pdfium JNI | `render/**`, `cpp/pdfium_shim.cpp` | spec, AGENTS, build.gradle | `SeekableSource.kt`, pinned AARs | `7482899` |
| D | Kotlin MethodChannel + glue | `LocusPlugin.kt`, `diagnostics/**` | spec, AGENTS, channel | `LocusChannel.kt`, A/B/C APIs | `7482899` |
| E | Flutter UI + state | `lib/main.dart`, `app.dart`, `core/{theme,errors,logging}.dart`, `features/**` | spec, AGENTS, contracts | `lib/core/contracts.dart` | `7482899` |
| F | Generated fixtures + tests | `test/**`, `tool/fixtures.py`, `android/app/src/test/**` | spec, AGENTS, contracts | `LocusBridge` | `7482899` |
| G | Canonical docs + notices | `README.md`, `docs/**`, `assets/THIRD_PARTY_NOTICES.md` | spec, decisions, idea.md | D1–D163 (rev 18) | `7482899` |
| H | Sweep + secret audit + CI | `tool/sweep.sh`, `tool/secret_audit.py`, `.github/workflows/ci.yml` | spec, AGENTS | `AGENTS.md` commands | `7482899` |

Integration: serial merges by harness, `flutter analyze` after each merge, full
`tool/sweep.sh` at the end, `scope-check.py` receipt per subagent diff.
