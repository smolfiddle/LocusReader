# Stage 6/7/9 Release Candidate Evidence (v1.5.0)

Artifact: `locus-reader-1.5.0.apk` (79201650 bytes)
Version: `1.5.0` (versionCode 13, package `dev.smolfiddle.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `2b4a98d7ab8827b44f56ad6cb0f8a41ccb7e24ea9f5c448641fc945242a21d3b` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus `dev.smolfiddle.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.5.0 EXPECTED_CODE=13 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 152 Flutter tests, 47 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1076 of 1076 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 45, D1 to D388, 0 OPEN, 1076 ACs, SHA-256 `31a8a882c906ecb71d8ab007f440dd5e6fc5233e43ba3559f8447cb639ff812a` |
| Emulator receipts | API 36 emulator confirmed Light retro Platinum default, file manager List/Grid and sort sheet controls, Note.txt top spacing, Reader toolbar progress scrubber, Settings Light selection, and Recently read toggle hiding home list while Clear recent books stayed visible with history, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D387 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D387 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, v1.4.3 APK `7184dafd...`, v1.4.4 APK `f89ca88f...`, and v1.4.5 APK `33e8f4cf...` signed with the current D314 certificate. Installing v1.5.0 updates v1.4.5 in place and keeps v1.4.4 alongside it because the application ID changed in v1.4.5.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.0 under D387. Direct phone acceptance remains the final human gate.
