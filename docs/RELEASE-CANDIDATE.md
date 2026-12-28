# Stage 6/7/9 Release Candidate Evidence (v1.4.2)

Artifact: `locus-reader-1.4.2.apk` (78744943 bytes)
Version: `1.4.2` (versionCode 9, package `dev.jjjarder.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `0786e9bca0e0bec105ff1bdeeb7c383448cf0417bcbe1d325a9449a1e8c53f48` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.4.2 EXPECTED_CODE=9 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 125 Flutter tests, 44 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 964 of 964 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 40, D1 to D363, 0 OPEN, 964 ACs, SHA-256 `414d00e564aab07131d1186cb9f72f1dbccb205cd5ec9efe29f9305a805f647b` |
| Emulator receipts | API 36 emulator checks cover Horizontal/Vertical modes, edge-tap disable, natural scroll direction, full-width scrubber, CBZ cover and Recents reopen, EPUB exact position restore, Reader settings actions, and Dark label, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D361 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D361 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, and v1.4.1 APK `e15029bc...` signed with the current D314 certificate. Installing v1.4.2 over v1.4.1 works in place.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.2 under D361. Direct phone acceptance remains the final human gate.
