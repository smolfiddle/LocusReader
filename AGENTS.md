# Locus Reader, Agent Rules (The Artifact Method)

The specification file `spec/spec.md` is the source of truth. Read it before any
implementation work. If reality contradicts it, stop and ask; spec amendments
are deliberate and attributed (D1–D400), never silent.

Lane: `brownfield-extension` (Stage 9 released v1.5.3, FROZEN rev 51, D1–D400, 1131 ACs;
baseline: v1.5.2 commit `cef3865`; spec SHA-256 `a7c6c3cf3a0951ea7b8855a9c8123a3b6aef4bf14b90afe96ced158453099936`; ruleset-2 contract hash `a38fb8a8d6613b41bf0c53560b5e42d6b0e16431ec7c6807428d46eef74d6b19`)
Risk tier: `Full` (untrusted media corpora, native PDF bridge, new `MANAGE_EXTERNAL_STORAGE` permission)
(`/home/jjjarder/.agents/skills/the-artifact-method/references/lanes.md`).
Seed concept: `../idea.md` (non-normative).

## Non-negotiables

- **Analyzer loop.** Run `flutter analyze` after every few files. Zero issues
  before continuing. Report analyzer output verbatim, never summarized away.
- **Tests before push.** Run `tool/sweep.sh` fully green before any push. Never
  push a red tree.
- **Never push without being asked.** Commit locally at stage completion;
  pushing, tagging, and releasing are human gates (D46) (D69).
- **Never commit secrets.** No signing material, keys, tokens, or
  `key.properties`-style files. `tool/secret_audit.py` verifies before push.
- **Fix, don't feature-add.** During defect rounds, change only what the defect
  requires. Scope changes go back to the spec and the human.
- **Claims need receipts.** Every "done" or "fixed" carries evidence: command
  output, test results, screenshots, checksums. Android behavior needs a
  numbered `uitap.py shot` plus command stdout.
- **Comments earn their place.** Keep why, invariants, contracts, and decision
  citations (e.g. `// D32: mode "r" only`); no narration, commented-out code,
  or changelogs.
- **Scope discipline.** In parallel build, subagents write only inside their
  declared `write_scope` in `PARTITION.json`; shared surfaces are harness-only.
- **No-copy invariant.** No code path writes book bytes outside `session.db`.
  No file descriptor is opened with `"w"`, `"rw"`, `"wt"`, or `"rwd"` (D32).
  Direct local-storage books use `"r"`-only `ParcelFileDescriptor`s through Tier 1
  under D316; absolute paths are never displayed, logged, or exported.

## Commands

- Analyze: `flutter analyze`
- Test: `flutter test && (cd android && ./gradlew testDebugUnitTest --stop)`
- Build: `flutter build apk --debug`
- Sweep: `bash tool/sweep.sh`
- Run/lint/format: `dart format --output=none --set-exit-if-changed lib test`
- Spec gates: `verify-spec-outputs.sh spec && spec-logical.py validate --spec-dir spec`
- Android driver: `python3 /home/jjjarder/.agents/skills/the-artifact-method/scripts/uitap.py`

## Workflow expectations

- Read `HANDOFF.md` at session start and verify its contract hash; write a
  fresh one after each gate, at session end, and before any context reset.
- Close every stage or gate with a `## What's next?` section derived from
  `/home/jjjarder/.agents/skills/the-artifact-method/references/whats-next.md`.
- Pick the context state on purpose: cold for review and spec checks, grounded
  for implementation.
- Before announcing any re-freeze, run `verify-spec-outputs.sh spec` and
  `spec-logical.py validate --spec-dir spec` (D400 ruleset-2 contract).
- Follow stage order: correctness → design → package → test → fix → release.
- Keep prompts as pointers. Context belongs in files: `spec/`, `docs/`, this file.
- Prefer small, honest commits with conventional messages.

## Open loops

Record honestly in `README.md` and release notes: what was not tested, not
metered, or not secured yet. Do not silently drop known gaps.
