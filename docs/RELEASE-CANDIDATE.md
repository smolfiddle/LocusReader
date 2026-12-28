# Stage 6/7/9 Release Candidate Evidence (v1.4.5)

Artifact: `locus-reader-1.4.5.apk` (79021576 bytes)
Version: `1.4.5` (versionCode 12, package `dev.smolfiddle.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `33e8f4cfe453ed1be624146561419fb1f0473eea348c327354d9aa895ebe5d48` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus `dev.smolfiddle.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.4.5 EXPECTED_CODE=12 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 137 Flutter tests, 46 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1032 of 1032 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 44, D1 to D380, 0 OPEN, 1032 ACs, SHA-256 `92d01696ed9c5627a6da64f4339cc3e1da48936d149f8de88f99ef4abf1e5ce9` |
| Emulator receipts | API 36 emulator installed signed v1.4.5 APK as `dev.smolfiddle.locusreader` and launched the clean first-run Picker home, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D379 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D379 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, v1.4.3 APK `7184dafd...`, and v1.4.4 APK `f89ca88f...` signed with the current D314 certificate. Because the application ID changed to `dev.smolfiddle.locusreader`, installing v1.4.5 keeps v1.4.4 alongside it instead of updating in place.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.5 under D379. Direct phone acceptance remains the final human gate.
