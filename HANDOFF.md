# HANDOFF — v1.2 Reader Architecture Amendment, Cold Review Disposition Complete

Lane: `brownfield-extension` (Stage 2 FROZEN revision 32; parallel build authorized)
Contract: `spec/spec.md` REVIEW revision 32, D1–D312, 0 OPEN, single-claim ACs
Pinned baseline: GitHub Release `v1.1.0` asset `locus-reader-1.1.0.apk` (`93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f`, fetched via `gh release download v1.1.0 --repo smolfiddle/LocusReader --pattern locus-reader-1.1.0.apk --pattern SHA256SUMS` and `sha256sum -c SHA256SUMS`), the 8 committed flows `spec/flows/ac-54.json`, `ac-55.json`, `ac-56.json`, `ac-62.json`, `ac-63.json`, `ac-73.json`, `ac-75.json`, `ac-112.json`, `bash tool/sweep.sh` (14 gates, 72 Flutter plus 26 JVM tests), and `build/corpus-gate-verdict.json` (`corpus_sha256=1f47236ec095540f8238ae299a3275a0df91a25b36847003873adaa68cf75218`, `pin_sha256=2dbe814b441cfedbffd417f1ad37226f0c68a703cef3b00546f170e79ccaac41`, 39 of 39 files).

State: six read-only diagnostic lenses complete. Cold spec reviewer returned 8 blockers, 7 majors, 3 minors, 2 nits in round 1 and 3 blockers, 5 majors, 1 minor, 2 nits in round 2; all addressed across four cold-review disposition rounds in D303–D312 and FROZEN revision 32. Verifiers green: `verify-spec-outputs.sh` PASS (623 normative statements traced), `spec-diff.py --snapshot spec/freeze-snapshot.json` PASS, `ac-runner.py coverage` PASS 576/576. `docs/V12-INTERFACES.md` freezes v1.2 channel schemas and `tool/xhtml-entities.json` pins the 253-name entity table (252 HTML4 plus XML apos).

## What's next?
1. Cold reviewer disposition loop on REVIEW revision 32, then set FROZEN revision 32, save `spec/freeze-snapshot.json`, and run the Stage 2 parallel build under a committed `PARTITION-V12.json`.
2. Stage 4 correctness and security audit swarms, Stage 5 design swarm, Stage 6b/7 device acceptance with real browsing of books, manga, and light novels on all 39 corpus files (D290), then Stage 9 only after explicit Oracle release authorization (D46/D69/D259).
3. Human gates remain: on-device install confirmation on Tecno Spark 30C, human acceptance of manually declared ACs, and public release authorization for v1.2.0.
