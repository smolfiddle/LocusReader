# Stage 2 Work Order (v1.1, FROZEN revision 27)

Lane: `brownfield-extension`. Parallel proposers, one serial integrator (main context).

## Rules
- Write only inside your declared `write_scope` in `PARTITION.json`.
- Never edit harness-owned shared surfaces. Request changes in your receipt.
- Frozen interfaces: `docs/V11-INTERFACES.md`, `spec/spec.md` §3.13–§3.14, `AGENTS.md`.
- No book bytes outside memory or `session.db`. `"r"`-only PFD, `SeekableSource`-only parsers, no `file://`.
- No user corpus binaries committed. Deterministic generated fixtures only.
- Run scoped checks where possible; full `flutter analyze`, Gradle tests, and `tool/sweep.sh` are serialized by the harness.
- Receipt shape: `lane | diff/ref | files touched | scoped analyzer/test output | interface requests | declared gaps | evidence per claim`.

## Harness sequence
1. Pin interfaces, commit baseline, run `scope-check.py` partition selftest.
2. Fan out W1..W10 in parallel.
3. Serial integration: merge each worker's diff, run `flutter analyze` after each batch, resolve interface requests in harness-owned files.
4. Full `tool/sweep.sh`, then Stage 3/4/5/6b/7 gates.
