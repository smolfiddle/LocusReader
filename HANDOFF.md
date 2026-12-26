# HANDOFF — Stage 7 paused for sleep (v1.2.0 candidate)

Lane: `brownfield-extension`
Contract: `spec/spec.md` FROZEN revision 32, D1–D313, 0 OPEN, 576 single-claim ACs
Contract hash (spec/spec.md): recompute with `sha256sum spec/spec.md` on resume
Pinned baseline: `v1.1.0` GitHub Release APK `93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f`, 8 committed `spec/flows/ac-*.json`, `bash tool/sweep.sh`, `build/corpus-gate-verdict.json` (`corpus_sha256=1f47236ec095540f8238ae299a3275a0df91a25b36847003873adaa68cf75218`).

State:
- Stage 2 committed `e7264b5`, Stage 4 fix `aa75ca2`, Stage 5 polish `16521e2`. Uncommitted local work at pause: real restore fixes (`LibraryDb.mergeRowsLocked` preserves saved progress/locator across identity merge; `LocusPlugin.finishOpen` hashes seekable sources eagerly), CSP nonce injection and cached trusted-origin check in `EpubPlatformView`, `virtualAsset` data-URL pass-through and `historyUrl`, version bump to `1.2.0+5`, conditional public release authorization D313, draft `docs/RELEASE-NOTES-V12.md`, and Stage 7 driver/gate fixes.
- Real device browsing confirmed: Bofuri cover, real chapter prose, TOC titles, fine CFI progress, exact position restore after close/reopen, CBZ page restore, PDF page advance/restore, AZW3 browser unsupported copy.
- Stage 7 evidence in `/tmp/opencode/v12-final-ev` (39 receipts) and `/tmp/opencode/v12-final-shots`. Last full verdict `/tmp/opencode/v12-final-verdict2.json` was 17 pass / 22 fail before the final scrubber-tap fix. Bofuri smoke with final driver passed all gate checks (`cfi_progress [0.0881, 0.3282]`, chapters 3→12). Retry of the 22 failing SHAs (`/tmp/opencode/v12-retry-shas2.txt`) was stopped after 5 files by user request; `/tmp/opencode/v12-retry3.log` has its partial output.
- All background processes stopped: driver, uitap, flutter_tester, emulator, Gradle daemons. No push, tag, or public release performed.

## Tomorrow's first steps
1. `cd /home/jjjarder/Desktop/PROJECTS/SMOLFIDDLE/WeebReader/LocusReader && git add -A && git commit -m "fix: preserve reading position across reopen and align v1.2 browsing gate (D313)"` (verify `.uitap` is absent first).
2. `bash tool/sweep.sh` (must PASS 14 gates) and `flutter build apk --debug` (no `INTERNET`).
3. Boot AVD `Medium_Phone_API_36.1 -memory 768 -wipe-data`, install debug APK, pin `/sdcard/LocusCorpus` via Browse folders, then re-run the remaining 22 SHAs:
   `python3 tool/run_corpus_device.py --corpus-root /home/jjjarder/Desktop/LN-MANGA_ETC --evidence /tmp/opencode/v12-final-ev --shots /tmp/opencode/v12-final-shots --only-sha "$(cat /tmp/opencode/v12-retry-shas2.txt)"`
4. `python3 tool/corpus_gate.py --corpus-root /home/jjjarder/Desktop/LN-MANGA_ETC --evidence /tmp/opencode/v12-final-ev --shots /tmp/opencode/v12-final-shots` → require PASS 39/39.
5. Stage 6/9: production-sign `v1.2.0+5` APK with `/tmp/opencode/locus-release.jks` (v1+v2+v3, pinned cert `e0b2b8bb…`), `EXPECTED_VERSION=1.2.0 EXPECTED_CODE=5 bash tool/verify-release-signing.sh`, copy release notes and evidence bundle to `../release/v1.2.0/`, commit locally, then push/tag/release on GitHub under D313 (Oracle authorized conditional on green gates).
6. Stop Gradle daemons and emulator after runs; kill leaked `flutter_tester`.

Human gates remaining: on-device install confirmation on Tecno Spark 30C; human acceptance signature on manually declared ACs.
