# HANDOFF — v1.2.0 released with Oracle override (D313, D314, D315)

Lane: `brownfield-extension`
Contract: `spec/spec.md` FROZEN revision 34, D1–D315, 0 OPEN, 576 single-claim ACs
Contract hash: `d0ae6480c48acd6d33e7b0b8a99497d6b458d8135d4f5c5c64d90b540c3f2be2`
Release: `v1.2.0`, versionCode 5, APK SHA-256 `5f4c7e8c1e45ea8624c7104a052c7798203666a6d3240edf739c873126177574`, certificate SHA-256 `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`.
Release assets: `../release/v1.2.0/locus-reader-1.2.0.apk`, `locus-reader-1.2.0-evidence.zip`, `SHA256SUMS`, notes, candidate, manifest, evidence folder.

## State
- v1.2 reader architecture integrated and fixed through Stage 4/5 plus the real-device fixes in commit `53cb6a3`.
- Release-blocking PDF defect found and fixed during Stage 7 rerun: Kotlin `internal external` JNI names were mangled to `$app_debug`, `FPDF_GetPageSizeByIndex` was unreliable, and the per-document `FPDF_FILEACCESS.m_Param` context was stack-allocated and dangled. Fixes: public `@JvmStatic external` entry points in `PdfiumBridge.kt`, `FPDF_LoadPage` plus `FPDF_GetPageWidthF/HeightF`, and heap-owned per-document contexts freed in `nativeClose`.
- Corpus harness `tool/run_corpus_device.py` hardened with real reader-content verification, pixel-based reader detection, jump retries while loading, minimum-slider drag, streamed PDF scanning, and deterministic navigation.
- New signing key generated under D314 after the old `/tmp` keystore was lost with a PC restart: `~/.locus-signing/locus-release.jks`, backed up at `~/Desktop/LocusReader-Signing-Backup/` with `signing.env` and README. Never commit these.
- Sweep PASS 14 gates (86 Flutter tests, 0 analyzer issues, 0 secret findings). Signing gate PASS v1+v2+v3, pinned cert, version 1.2.0/5, no INTERNET, notices parity. AC coverage PASS 576/576.
- Public GitHub release `v1.2.0` published under D313, D314, D315. The Oracle directed release for direct phone testing before the emulator corpus rerun and 8 device flows were completed.

## Open loops
- Full 39-file corpus gate not green yet. Interrupted rerun has 30 of 39 receipts under `../release/v1.2.0/evidence/corpus/`. Remaining harness/app issues seen: slow emulator timing, `page did not render` readiness on a few EPUB/PDF titles, deep first-page position on large PDFs, one lowmemorykiller slowdown.
- 8 mapped device flows not rerun on v1.2.0.
- Direct testing on the Tecno Spark 30C and human acceptance signature are pending.
- v1.1.0 installs must be uninstalled before installing v1.2.0 because the signing identity changed in D314.
