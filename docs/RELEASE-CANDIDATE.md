# Stage 6/7/9 Release Candidate Evidence (v1.4.3)

Artifact: `locus-reader-1.4.3.apk` (78810477 bytes)
Version: `1.4.3` (versionCode 10, package `dev.jjjarder.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `7184dafdd149c41900b75f87aa1996dd929e4743f5a95b1b81faf74e56430c1c` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.4.3 EXPECTED_CODE=10 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 133 Flutter tests, 45 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1002 of 1002 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 41, D1 to D371, 0 OPEN, 1002 ACs, SHA-256 `11dfe461c10d879ad499623ca73a561e935c39ac9369a2d467d49946171e0c3d` |
| Emulator receipts | API 36 emulator checks cover Pinned folders home bar, fast Vertical CBZ scroll, white Horizontal image page, return to Download folder after Reader close, mode selector sheet, persistent bottom progress with restored toolbar buttons, live typography and padding steppers, and numeric entry dialog, recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D370 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D370 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, and v1.4.2 APK `0786e9bc...` signed with the current D314 certificate. Installing v1.4.3 over v1.4.2 works in place.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.3 under D370. Direct phone acceptance remains the final human gate.
