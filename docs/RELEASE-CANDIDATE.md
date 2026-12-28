# Stage 6/7/9 Release Candidate Evidence (v1.4.4)

Artifact: `locus-reader-1.4.4.apk` (79021582 bytes)
Version: `1.4.4` (versionCode 11, package `dev.jjjarder.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `f89ca88f9a1a2991343581dc9e5c7f7358a27fb4067e86c12d138f9d12025049` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.4.4 EXPECTED_CODE=11 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 137 Flutter tests, 46 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1021 of 1021 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 42, D1 to D377, 0 OPEN, 1021 ACs, SHA-256 `bb7d2cb3b5b5188cfa1bf2256a6c464c35a75c5ed3b03c6233f9123ba3ff7184` |
| Emulator receipts | API 36 emulator checks cover visible CBZ and EPUB Recents covers, Clear recent books cancel confirm and empty home, hidden progress scrubber with toolbar hidden and restored with toolbar, clean Reader, Locations, Download folder, Settings, and Reader settings screenshots, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D376 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D376 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, and v1.4.3 APK `7184dafd...` signed with the current D314 certificate. Installing v1.4.4 over v1.4.3 works in place.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.4 under D376. Direct phone acceptance remains the final human gate.
