# Stage 6/7/9 Release Candidate Evidence (v1.5.1)

Artifact: `locus-reader-1.5.1.apk` (79201653 bytes)
Version: `1.5.1` (versionCode 14, package `dev.smolfiddle.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `c92d33abc355cbe193a657017a341958e54ca61dc18061fb9595fbd43b6e6df0` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus `dev.smolfiddle.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.5.1 EXPECTED_CODE=14 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 154 Flutter tests, 48 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1097 of 1097 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 47, D1 to D391, 0 OPEN, 1097 ACs, SHA-256 `866e221ee381a5a69444e8bd8ed56784c5814f4be5409e10e3adaa206d1c46d8` |
| Emulator receipts | API 36 emulator verified install over v1.5.0, versionName 1.5.1 and versionCode 14, Tearmoon EPUB recents open without error prompt, Ch 2 CBZ pages 1 and 2, plus same-code D389 checks for Horizontal and Vertical modes, Note TXT, Bofuri EPUB, Ch 1 CBZ, Arc Upheaval PDF, and Grid edge tap, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D390 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D390 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, v1.4.3 APK `7184dafd...`, v1.4.4 APK `f89ca88f...`, v1.4.5 APK `33e8f4cf...`, and v1.5.0 APK `2b4a98d7...` signed with the current D314 certificate. Installing v1.5.1 updates v1.5.0 in place and keeps v1.4.4 alongside it because the application ID changed in v1.4.5.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.1 under D390. Direct phone acceptance remains the final human gate.
